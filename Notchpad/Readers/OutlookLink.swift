import AppKit
import NotchpadCore

/// A published Outlook calendar link (.ics), kept in the Keychain because anyone with it can read the calendar.
@MainActor
final class OutlookLink {
    private let keychain = KeychainItem(service: "com.alperengokbak.notchpad.outlook-link",
                                        label: "Notchpad Outlook calendar link")
    private(set) var url: URL?

    init() {
        url = keychain.read().flatMap { String(data: $0, encoding: .utf8) }.flatMap(ICSCalendar.link(from:))
    }

    var isSet: Bool { url != nil }

    func set(_ link: URL) {
        keychain.save(Data(link.absoluteString.utf8))
        url = link
        DebugTools.log("outlook link: set (\(link.host ?? ""))")
    }

    func remove() {
        keychain.delete()
        url = nil
        DebugTools.log("outlook link: removed")
    }

    /// Outlook on the web for this calendar: personal accounts live on outlook.live.com.
    var webCalendarURL: URL {
        let host = url?.host?.lowercased() ?? ""
        let personal = host.contains("live.com") || host == "outlook.com"
        return URL(string: personal ? "https://outlook.live.com/calendar/" : "https://outlook.office.com/calendar/")!
    }

    /// Today's meetings, or a short reason it failed. The calendar is read off the main thread.
    func todaysEvents(now: Date) async -> Result<[EventSummary], OutlookLinkError> {
        guard let url else { return .failure(.notSet) }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("text/calendar", forHTTPHeaderField: "Accept")
        let data: Data, response: URLResponse
        do {
            (data, response) = try await LimitedDownload.data(for: request, limit: ICSCalendar.maxBytes)
        } catch LimitedDownload.Failure.tooLarge {
            return .failure(.tooBig)
        } catch {
            return .failure(.offline)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            DebugTools.log("outlook link: HTTP \(status), \(data.count) bytes")
            return .failure(.linkStopped)
        }
        let calendar = Calendar.current
        do {
            return .success(try await Task.detached(priority: .utility) {
                try ICSCalendar.read(data, now: now, calendar: calendar)
            }.value)
        } catch ICSCalendar.ReadError.notACalendar {
            return .failure(.linkStopped)
        } catch {
            DebugTools.log("outlook link: refused (\(error))")
            return .failure(.tooBig)
        }
    }
}

enum OutlookLinkError: Error {
    case notSet, offline, linkStopped, tooBig

    var message: String {
        switch self {
        case .notSet: "No calendar link"
        case .offline: "Can't reach Outlook right now"
        case .linkStopped: "This calendar link stopped working. Publish it again and paste the new link."
        case .tooBig: "This calendar is too big for Notchpad to read"
        }
    }
}
