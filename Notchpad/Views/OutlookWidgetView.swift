import AppKit
import NotchpadCore
import SwiftUI

/// Outlook widget: today's meetings from a published Outlook calendar (or a Microsoft sign-in).
/// Without a calendar it shows its own setup, so nothing has to be configured anywhere else.
struct OutlookWidgetView: View {
    let inputs: WidgetInputs
    let size: WidgetSize

    private var meetings: [EventSummary] {
        Array(DayEvents.upcoming(inputs.outlookMeetings, now: inputs.now, calendar: .current, limit: 12)
            .prefix(size == .small ? 1 : size == .medium ? 3 : 4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: size == .small ? 3 : 6) {
            HStack(spacing: 5) {
                Text("OUTLOOK").font(.system(size: 10, weight: .medium)).tracking(0.6)
                    .foregroundStyle(Color(white: 0.55))
                Spacer()
                if case .failed(let message) = inputs.outlookStatus {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9))
                        .foregroundStyle(Color.orange).help(message)
                }
            }
            switch inputs.outlookStatus {
            case .notSet:
                setup
            case .loading where inputs.outlookMeetings.isEmpty:
                Text("Loading…").font(.system(size: 12)).foregroundStyle(Color(white: 0.6))
            default:
                if meetings.isEmpty {
                    if case .failed(let message) = inputs.outlookStatus, size != .small {
                        Text(message).font(.system(size: 11)).foregroundStyle(Color.orange).lineLimit(3)
                    } else {
                        Text("No more meetings today").font(.system(size: 12)).foregroundStyle(Color(white: 0.6))
                    }
                }
                ForEach(meetings) { m in
                    MeetingRow(meeting: m, now: inputs.now, compact: size == .small, showLocation: size == .wide,
                               onOpen: { inputs.actions.showMeeting(m) },
                               onJoin: m.meetingURL.map { url in { inputs.actions.joinMeeting(url) } })
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Setup inside the widget: copy the link in Outlook, then one click here.
    private var setup: some View {
        VStack(alignment: .leading, spacing: 6) {
            if size != .small {
                Text("In Outlook on the web: Settings → Calendar → Shared calendars → Publish a calendar (\u{201C}Can view all details\u{201D}). Copy the ICS link, then:")
                    .font(.system(size: 10.5)).foregroundStyle(Color(white: 0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            pill("Paste calendar link", systemImage: "doc.on.clipboard", primary: true, action: inputs.actions.pasteOutlookLink)
                .help("Copy your Outlook calendar's ICS link first. In Outlook on the web: Settings → Calendar → Shared calendars → Publish a calendar.")
            if inputs.outlookCanSignIn {
                pill("Sign in with Microsoft", systemImage: "person.crop.circle", primary: false, action: inputs.actions.connectOutlook)
            } else if size != .small {
                Button(action: inputs.actions.useOrganisationApp) {
                    Text("Work account with no publishing? Use my organisation's app…")
                        .font(.system(size: 10.5)).underline().foregroundStyle(Color(white: 0.6))
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .help("For full meeting details through a Microsoft sign-in. Needs a Notchpad app registration from your IT team.")
            }
        }
    }

    private func pill(_ title: String, systemImage: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(primary ? Color.black : Color.white)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(primary ? Color.white : Color(white: 0.2)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// One meeting: Outlook-blue bar, title, time (and place), with a camera button for Teams/Zoom.
struct MeetingRow: View {
    let meeting: EventSummary
    let now: Date
    var compact = false
    var showLocation = false
    let onOpen: () -> Void
    let onJoin: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color(red: meeting.red, green: meeting.green, blue: meeting.blue))
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(meeting.title).font(.system(size: 12, weight: .semibold)).lineLimit(compact ? 2 : 1)
                        Text(timeLine).font(.system(size: 11)).foregroundStyle(isNow ? Color.green : Color(white: 0.6))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Details")
            if let onJoin {
                Button(action: onJoin) {
                    Image(systemName: "video.fill").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 18)
                        .background(Capsule().fill(Color(red: 0.31, green: 0.35, blue: 0.86)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Join")
            }
        }
    }

    private var isNow: Bool { meeting.start <= now && meeting.end > now }

    private var timeLine: String {
        let text = DayEvents.timeText(meeting, calendar: .current)
        var line = isNow ? "Now · until \(text.components(separatedBy: " – ").last ?? text)"
            : (compact ? (text.components(separatedBy: " – ").first ?? text) : text)
        if showLocation, let place = meeting.location, !place.isEmpty { line += " · \(place)" }
        return line
    }
}

/// The card over the widgets with a meeting's details. Read-only.
struct MeetingDetailsCard: View {
    let meeting: EventSummary
    let onJoin: (URL) -> Void
    let onOpenOutlook: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(meeting.calendarID.hasPrefix("outlook") ? "OUTLOOK MEETING" : "EVENT")
                    .font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Color(white: 0.55))
                Spacer()
                if let onOpenOutlook { textButton("Open Outlook", action: onOpenOutlook) }
                textButton("Close", action: onClose)
                if let url = meeting.meetingURL {
                    Button { onJoin(url) } label: {
                        Label("Join", systemImage: "video.fill")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 4)
                            .background(Capsule().fill(Color(red: 0.31, green: 0.35, blue: 0.86))).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(meeting.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
            VStack(alignment: .leading, spacing: 3) {
                detail("clock", meeting.isAllDay ? "All day" : DayEvents.timeText(meeting, calendar: .current))
                if let place = meeting.location { detail("mappin.and.ellipse", place) }
                if let who = meeting.organizer { detail("person", who) }
            }
            if let notes = meeting.notes, !notes.isEmpty {
                Text(notes).font(.system(size: 11)).foregroundStyle(Color(white: 0.75))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .help(notes)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(white: 0.22), lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .onExitCommand(perform: onClose)
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(Color(white: 0.5)).frame(width: 12)
            Text(text).font(.system(size: 12)).foregroundStyle(Color(white: 0.85)).lineLimit(1)
        }
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(white: 0.8))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Color(white: 0.18))).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
