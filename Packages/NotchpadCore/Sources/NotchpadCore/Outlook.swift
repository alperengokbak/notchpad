import CryptoKit
import Foundation

/// What the Outlook widget shows above its meetings.
public enum OutlookStatus: Equatable, Sendable {
    /// No calendar link and no Microsoft sign-in yet: the widget shows its setup.
    case notSet
    case loading
    case ok(Date)
    /// Shown in orange; meetings from the last good update stay on screen.
    case failed(String)
}

/// Outlook calendar through Microsoft Graph: sign-in URLs, token replies and today's events.
/// The network calls and the sign-in window live in the app; everything here is plain data in, data out.
public enum Outlook {
    /// "common" accepts both work or school accounts and personal Microsoft accounts. A company's own
    /// app registration only works with that company's directory (its tenant ID or domain) instead.
    public static func authority(tenant: String = "common") -> String {
        "https://login.microsoftonline.com/\(tenant)/oauth2/v2.0"
    }

    /// An Application (client) ID: a GUID.
    public static func isClientID(_ s: String) -> Bool {
        UUID(uuidString: s.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    /// A Directory (tenant) ID (GUID) or the company's domain (example.com). Nil if it's neither.
    public static func tenant(from s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if UUID(uuidString: t) != nil { return t }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-.")
        guard t.contains("."), !t.hasPrefix("."), !t.hasSuffix("."), t.unicodeScalars.allSatisfy(allowed.contains)
        else { return nil }
        return t
    }
    /// Read-only: today's events and the account name. offline_access gives a refresh token.
    public static let scopes = "offline_access User.Read Calendars.Read"
    public static let callbackScheme = "notchpad"
    public static let redirectURI = "notchpad://auth"
    public static let calendarID = "outlook"
    /// Outlook blue, sRGB.
    public static let color = (red: 0.06, green: 0.42, blue: 0.74)

    public struct PKCE: Equatable, Sendable {
        public let verifier: String
        public let challenge: String
    }

    /// A PKCE pair. `bytes` only for tests; normally 32 random bytes.
    public static func makePKCE(bytes: [UInt8]? = nil) -> PKCE {
        let raw = bytes ?? (0..<32).map { _ in UInt8.random(in: .min ... .max) }
        let verifier = base64URL(Data(raw))
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        return PKCE(verifier: verifier, challenge: challenge)
    }

    public static func authorizeURL(clientID: String, tenant: String = "common", pkce: PKCE, state: String) -> URL {
        var c = URLComponents(string: authority(tenant: tenant) + "/authorize")!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_mode", value: "query"),
            URLQueryItem(name: "scope", value: scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        return c.url!
    }

    public enum SignInError: Error, Equatable, Sendable {
        /// Microsoft said no, with its own message (for example an admin has to approve the app).
        case refused(String)
        /// The reply wasn't for this sign-in.
        case stateMismatch
        case malformed
    }

    /// The authorisation code from the redirect, after checking `state`.
    public static func code(fromCallback url: URL, expectedState: String) -> Result<String, SignInError> {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") {
            return .failure(.refused(value("error_description") ?? error))
        }
        guard value("state") == expectedState else { return .failure(.stateMismatch) }
        guard let code = value("code"), !code.isEmpty else { return .failure(.malformed) }
        return .success(code)
    }

    public static func tokenURL(tenant: String = "common") -> URL { URL(string: authority(tenant: tenant) + "/token")! }

    public static func codeRedemptionBody(clientID: String, code: String, verifier: String) -> Data {
        form([("client_id", clientID), ("grant_type", "authorization_code"), ("code", code),
              ("redirect_uri", redirectURI), ("code_verifier", verifier), ("scope", scopes)])
    }

    public static func refreshBody(clientID: String, refreshToken: String) -> Data {
        form([("client_id", clientID), ("grant_type", "refresh_token"), ("refresh_token", refreshToken),
              ("scope", scopes)])
    }

    public struct Tokens: Equatable, Sendable {
        public var accessToken: String
        /// Microsoft usually sends a new refresh token with every reply; nil = keep the old one.
        public var refreshToken: String?
        public var expiresAt: Date
    }

    public enum TokenReply: Equatable, Sendable {
        case tokens(Tokens)
        /// The refresh token no longer works (revoked, expired, password changed): sign in again.
        case signInAgain(String)
        case failed(String)
    }

    public static func parseTokenReply(_ data: Data, now: Date) -> TokenReply {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failed("unreadable reply")
        }
        if let error = json["error"] as? String {
            let message = (json["error_description"] as? String).map(firstLine) ?? error
            return ["invalid_grant", "interaction_required", "consent_required"].contains(error)
                ? .signInAgain(message) : .failed(message)
        }
        guard let access = json["access_token"] as? String, !access.isEmpty else { return .failed("no access token") }
        let seconds = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? String ?? "") ?? 3600
        // A minute early, so a token never runs out in the middle of a request.
        return .tokens(Tokens(accessToken: access, refreshToken: json["refresh_token"] as? String,
                              expiresAt: now.addingTimeInterval(max(0, seconds - 60))))
    }

    public static let meURL = URL(string: "https://graph.microsoft.com/v1.0/me?$select=displayName,mail,userPrincipalName")!

    /// The email to show in the menu: `mail`, else the sign-in name.
    public static func accountName(fromMe data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for key in ["mail", "userPrincipalName", "displayName"] {
            if let v = json[key] as? String, !v.isEmpty { return v }
        }
        return nil
    }

    /// Events from the start of today to the start of tomorrow (local time), times in UTC.
    /// Send with the header `Prefer: outlook.timezone="UTC"`.
    public static func calendarViewURL(now: Date, calendar: Calendar) -> URL {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        var c = URLComponents(string: "https://graph.microsoft.com/v1.0/me/calendarView")!
        c.queryItems = [
            URLQueryItem(name: "startDateTime", value: f.string(from: start)),
            URLQueryItem(name: "endDateTime", value: f.string(from: end)),
            URLQueryItem(name: "$select", value: "id,subject,start,end,isAllDay,isCancelled,location,onlineMeeting,bodyPreview,organizer"),
            URLQueryItem(name: "$orderby", value: "start/dateTime"),
            URLQueryItem(name: "$top", value: "50"),
        ]
        // `+` in the offset must stay a literal plus, not a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }

    public static let preferUTC = "outlook.timezone=\"UTC\""

    /// Graph's calendarView reply → events. Nil when the reply isn't a calendarView list.
    public static func parseEvents(_ data: Data) -> [EventSummary]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let values = json["value"] as? [[String: Any]] else { return nil }
        return values.compactMap { v in
            guard v["isCancelled"] as? Bool != true,
                  let id = v["id"] as? String,
                  let start = graphDate(v["start"]), let end = graphDate(v["end"]) else { return nil }
            let location = (v["location"] as? [String: Any])?["displayName"] as? String
            let join = ((v["onlineMeeting"] as? [String: Any])?["joinUrl"] as? String).flatMap(URL.init(string:))
            let title = (v["subject"] as? String).map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            let organizer = (((v["organizer"] as? [String: Any])?["emailAddress"] as? [String: Any])?["name"] as? String)
            let notes = (v["bodyPreview"] as? String).map(ICSCalendar.cleanNotes).flatMap { $0.isEmpty ? nil : $0 }
            return EventSummary(id: "outlook:" + id, title: title.isEmpty ? "(No title)" : title,
                                start: start, end: end, isAllDay: v["isAllDay"] as? Bool ?? false,
                                red: color.red, green: color.green, blue: color.blue,
                                calendarID: calendarID, isEditable: false,
                                meetingURL: join ?? MeetingLink.find(in: [location, v["bodyPreview"] as? String]),
                                location: location.flatMap { $0.isEmpty ? nil : $0 }, organizer: organizer, notes: notes)
        }
    }

    /// `{"dateTime": "2026-11-30T09:00:00.0000000", "timeZone": "UTC"}` → Date.
    static func graphDate(_ any: Any?) -> Date? {
        guard let dict = any as? [String: Any], let text = dict["dateTime"] as? String, text.count >= 19 else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: (dict["timeZone"] as? String) ?? "UTC") ?? TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.date(from: String(text.prefix(19)))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func firstLine(_ s: String) -> String {
        String(s.split(whereSeparator: \.isNewline).first ?? Substring(s))
    }

    private static func form(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(pairs.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $1)" }
            .joined(separator: "&").utf8)
    }
}
