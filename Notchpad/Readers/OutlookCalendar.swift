import AppKit
import AuthenticationServices
import NotchpadCore
import Security

/// Today's events from an Outlook calendar (work, school or personal Microsoft account) through Microsoft Graph.
/// Read-only. The refresh token sits in the login Keychain; nothing else about the account is stored.
@MainActor
final class OutlookCalendar: NSObject {
    enum State: Equatable {
        case notConnected
        case connected(account: String)
        /// Microsoft stopped accepting the saved sign-in (password change, revoked, long unused).
        case needsSignIn(account: String)
    }

    /// The app registration's client ID, from Info.plist. Empty = this build has no Outlook support.
    let clientID: String = (Bundle.main.object(forInfoDictionaryKey: "NotchpadOutlookClientID") as? String ?? "")
        .trimmingCharacters(in: .whitespaces)
    var isAvailable: Bool { !clientID.isEmpty }

    private(set) var state: State = .notConnected
    private var accessToken: (value: String, expiresAt: Date)?
    private var session: ASWebAuthenticationSession?
    private let keychain = Keychain(service: "com.alperengokbak.notchpad.outlook")

    override init() {
        super.init()
        if let saved = keychain.read() {
            state = .connected(account: saved.account)
        }
    }

    // MARK: Sign-in

    /// Opens Microsoft's sign-in page. Calls back with nil on success, else a short message for a toast.
    func connect(completion: @escaping @MainActor (String?) -> Void) {
        guard isAvailable else { return completion("Outlook isn't set up in this build") }
        let pkce = Outlook.makePKCE()
        let state = UUID().uuidString
        let url = Outlook.authorizeURL(clientID: clientID, pkce: pkce, state: state)
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: Outlook.callbackScheme) { [weak self] callback, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.session = nil
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    return completion("Sign-in cancelled")
                }
                guard let callback else { return completion("Sign-in failed") }
                switch Outlook.code(fromCallback: callback, expectedState: state) {
                case .failure(.refused(let message)):
                    DebugTools.log("outlook: refused: \(message)")
                    completion(Self.short(message))
                case .failure:
                    completion("Sign-in failed")
                case .success(let code):
                    Task { completion(await self.redeem(code: code, verifier: pkce.verifier)) }
                }
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        self.session = session
        NSApp.activate(ignoringOtherApps: true)
        if !session.start() { self.session = nil; completion("Couldn't open the sign-in window") }
    }

    func disconnect() {
        keychain.delete()
        accessToken = nil
        state = .notConnected
        DebugTools.log("outlook: disconnected")
    }

    private func redeem(code: String, verifier: String) async -> String? {
        let body = Outlook.codeRedemptionBody(clientID: clientID, code: code, verifier: verifier)
        guard let reply = await tokenRequest(body) else { return "Couldn't reach Microsoft" }
        guard case .tokens(let tokens) = reply, let refresh = tokens.refreshToken else {
            if case .failed(let m) = reply { DebugTools.log("outlook: redeem failed: \(m)") }
            if case .signInAgain(let m) = reply { DebugTools.log("outlook: redeem failed: \(m)") }
            return "Sign-in failed"
        }
        accessToken = (tokens.accessToken, tokens.expiresAt)
        var request = URLRequest(url: Outlook.meURL, timeoutInterval: 15)
        request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
        let me = try? await URLSession.shared.data(for: request)
        let account = me.flatMap { Outlook.accountName(fromMe: $0.0) } ?? "Outlook"
        keychain.save(.init(account: account, refreshToken: refresh))
        state = .connected(account: account)
        DebugTools.log("outlook: connected")
        return nil
    }

    // MARK: Events

    /// Today's events, or nil when they couldn't be fetched (offline, signed out). Never throws.
    func todaysEvents(now: Date) async -> [EventSummary]? {
        guard case .connected = state, let token = await validAccessToken() else { return nil }
        var request = URLRequest(url: Outlook.calendarViewURL(now: now, calendar: .current), timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Outlook.preferUTC, forHTTPHeaderField: "Prefer")
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { accessToken = nil } // expired early; the next refresh gets a new one
        guard status == 200 else {
            DebugTools.log("outlook: calendarView HTTP \(status)")
            return nil
        }
        return Outlook.parseEvents(data)
    }

    private func validAccessToken() async -> String? {
        if let t = accessToken, t.expiresAt > Date() { return t.value }
        guard let saved = keychain.read() else { state = .notConnected; return nil }
        guard let reply = await tokenRequest(Outlook.refreshBody(clientID: clientID, refreshToken: saved.refreshToken)) else {
            return nil
        }
        switch reply {
        case .tokens(let t):
            accessToken = (t.accessToken, t.expiresAt)
            if let newRefresh = t.refreshToken, newRefresh != saved.refreshToken {
                keychain.save(.init(account: saved.account, refreshToken: newRefresh))
            }
            return t.accessToken
        case .signInAgain(let m):
            DebugTools.log("outlook: sign in again: \(m)")
            state = .needsSignIn(account: saved.account)
            return nil
        case .failed(let m):
            DebugTools.log("outlook: token refresh failed: \(m)")
            return nil
        }
    }

    private func tokenRequest(_ body: Data) async -> Outlook.TokenReply? {
        var request = URLRequest(url: Outlook.tokenURL, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return Outlook.parseTokenReply(data, now: Date())
    }

    /// Microsoft's messages start with a code ("AADSTS65001: The user or administrator has not consented…").
    private static func short(_ message: String) -> String {
        if message.contains("AADSTS65001") || message.localizedCaseInsensitiveContains("admin") {
            return "Your organisation's IT has to approve Notchpad first"
        }
        return "Sign-in failed"
    }
}

extension OutlookCalendar: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { NSApp.keyWindow ?? NSApp.windows.first ?? NSWindow() }
    }
}

/// One generic-password item in the login Keychain holding the account name and refresh token.
private struct Keychain {
    struct Saved: Codable { var account: String; var refreshToken: String }
    let service: String

    func read() -> Saved? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }

    func save(_ saved: Saved) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        let match: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if SecItemUpdate(match as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecItemNotFound {
            var add = match
            add[kSecAttrAccount as String] = "Outlook"
            add[kSecAttrLabel as String] = "Notchpad Outlook sign-in"
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    func delete() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }
}
