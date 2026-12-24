import AppKit
import EventKit
import Foundation
import NotchpadCore

/// Debug-only helpers: `--editor <kind>` opens the editor at launch (use with `--demo` for screenshots),
/// `--selftest-write` adds, changes and deletes one reminder and one event of its own, then quits.
/// `--menu-dump <kinds|all>` logs each widget's right-click menu; `--menu-action kind/Item/Subitem` runs one item.
/// `--selftest-volume` turns the player's volume down a little, mutes, unmutes, then puts it back as it was.
extension AppModel {
    func openEditorForDebug(_ kind: String) {
        switch kind {
        case "new-reminder":
            newReminder()
            // `--editor-title <text>`: a title already typed in (launch video frames).
            if let title = DebugTools.argument(after: "--editor-title"), case .reminder(var d)? = editor {
                d.title = title
                editor = .reminder(d)
            }
        case "edit-reminder": if let r = reminders.first { editReminder(r.id) }
        case "new-event": newEvent()
        case "edit-event": if let e = events.first { editEvent(e) }
        case "readonly-event":
            if var e = events.first { e.isEditable = false; editEvent(e) }
        case "focus-length": beginFocusMinutesTyping()
        case "quick-note": beginNoteEditing()
        case "mirror-busy": camera.showBusyForDebug()
        default: DebugTools.log("unknown editor kind: \(kind)")
        }
    }

    /// Round trip against the real stores, touching only items it created itself (unique title).
    /// Prints one line per step; "selftest: PASS" at the end when every step worked.
    func runWriteSelfTest() async {
        let tag = "Notchpad self-test \(UUID().uuidString.prefix(6))"
        var ok = true
        func step(_ name: String, _ passed: Bool) {
            print("selftest: \(name) \(passed ? "ok" : "FAILED")")
            fflush(stdout)
            ok = ok && passed
        }
        let cal = Calendar.current

        // Reminders
        _ = await remindersReader.requestAccess()
        step("reminders access", remindersReader.access == .granted)
        if remindersReader.access == .granted, let list = remindersReader.defaultListID {
            var draft = ReminderDraft.new(listID: list, now: Date(), calendar: cal)
            draft.title = tag
            draft.hasDue = false
            step("reminder add", remindersReader.save(draft))
            var found = await remindersReader.fetchIncomplete().first { $0.title == tag }
            step("reminder found", found != nil)
            if let r = found {
                var edit = ReminderDraft(editing: r, now: Date(), calendar: cal)
                edit.title = tag + " edited"
                step("reminder edit", remindersReader.save(edit))
                found = await remindersReader.fetchIncomplete().first { $0.id == r.id }
                step("reminder title changed", found?.title == tag + " edited")
                step("reminder delete", remindersReader.delete(r.id))
                let gone = await remindersReader.fetchIncomplete().contains { $0.id == r.id }
                step("reminder gone", !gone)
            }
        }

        // Calendar: 30 days ahead at 03:00, so no alert can fire before it's deleted.
        _ = await calendarReader.requestAccess()
        step("calendar access", calendarReader.access == .granted)
        if calendarReader.access == .granted, let calID = calendarReader.defaultCalendarID {
            let day = cal.date(byAdding: .day, value: 30, to: cal.startOfDay(for: Date()))!
            let start = cal.date(bySettingHour: 3, minute: 0, second: 0, of: day)!
            var draft = EventDraft.new(calendarID: calID, now: Date(), calendar: cal)
            draft.title = tag
            draft.moveStart(to: start)
            step("event add", calendarReader.save(draft))
            let store = calendarReader.store
            func find(_ title: String) -> EKEvent? {
                store.events(matching: store.predicateForEvents(withStart: start.addingTimeInterval(-60),
                                                                end: start.addingTimeInterval(7200), calendars: nil))
                    .first { $0.title == title }
            }
            if let e = find(tag), let id = e.eventIdentifier {
                step("event found", true)
                var edit = draft
                edit.id = id
                edit.occurrenceStart = e.startDate
                edit.title = tag + " edited"
                step("event edit", calendarReader.save(edit))
                step("event title changed", find(tag + " edited") != nil)
                step("event delete", calendarReader.delete(id, occurrence: e.startDate))
                step("event gone", find(tag + " edited") == nil)
            } else {
                step("event found", false)
            }
        }
        print("selftest: \(ok ? "PASS" : "FAIL")")
        fflush(stdout)
    }
}

extension AppModel {
    /// Round trip against the real player through the same calls the volume bar uses.
    /// Always quieter than before, never louder, and the original volume comes back at the end.
    func runVolumeSelfTest() async {
        var ok = true
        func check(_ name: String, _ pass: Bool) {
            ok = ok && pass
            DebugTools.log("selftest-volume: \(pass ? "ok  " : "FAIL") \(name)")
        }
        func pause() async { try? await Task.sleep(nanoseconds: 700_000_000) }
        let player = musicController
        func read() async -> Int? { await Task.detached { player.fetchVolume() }.value }
        guard let original = await read() else {
            DebugTools.log("selftest-volume: SKIP (\(musicSource.appName) is closed or may not be asked)")
            return
        }
        volume = VolumeLevel.unavailable.following(playerPercent: original)
        let target = max(original - 10, 5)
        for step in 0...10 { setVolume(Double(original + (target - original) * step / 10) / 100) }     // like dragging
        await pause()
        let set = await read()
        check("dragged to \(target), it is \(set ?? -1)", abs((set ?? -9) - target) <= 1)
        toggleMute()
        await pause()
        let muted = await read()
        check("mute", muted == 0)
        toggleMute()
        await pause()
        let back = await read()
        check("unmute brings \(target) back", abs((back ?? -9) - target) <= 1)
        player.setVolume(target - 3)     // changed in the player itself
        await pause()
        refreshVolume()
        await pause()
        check("the bar follows a change made in the player", abs(volume.playerPercent - (target - 3)) <= 1)
        setVolume(Double(original) / 100)
        await pause()
        let restored = await read()
        check("restored \(original)", abs((restored ?? -9) - original) <= 1)
        DebugTools.log("selftest-volume: \(ok ? "PASS" : "FAIL")")
    }
}

extension AppModel {
    /// Debug: log right-click menus (after the Music state has been read) and optionally run one item.
    func runMenuDebug() {
        refreshMusicMenuState()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            if let path = DebugTools.argument(after: "--menu-action") {
                let parts = path.split(separator: "/").map(String.init)
                guard let kind = parts.first.flatMap(WidgetKind.init(rawValue:)) else { DebugTools.log("menu action: bad kind"); return }
                var items = widgetMenuSection(for: kind).items
                var found: NSMenuItem?
                for title in parts.dropFirst() {
                    found = items.first { $0.title == title }
                    items = found?.submenu?.items ?? []
                }
                guard let found, found.isEnabled, let action = found.action else { DebugTools.log("menu action: not found or disabled: \(path)"); return }
                DebugTools.log("menu action: \(path)")
                NSApp.sendAction(action, to: found.target, from: found)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                if let list = DebugTools.argument(after: "--menu-dump") {
                    let kinds = list == "all" ? WidgetKind.allCases : list.split(separator: ",").compactMap { WidgetKind(rawValue: String($0)) }
                    for kind in kinds {
                        let section = widgetMenuSection(for: kind)
                        DebugTools.log("menu [\(section.title)]")
                        Self.dump(section.items, depth: 1)
                    }
                }
            }
        }
    }

    private static func dump(_ items: [NSMenuItem], depth: Int) {
        let pad = String(repeating: "  ", count: depth)
        for item in items.prefix(depth > 1 ? 6 : 50) {
            if item.isSeparatorItem { DebugTools.log("\(pad)----"); continue }
            let tick = item.state == .on ? "✓ " : ""
            let off = item.isEnabled ? "" : " (disabled)"
            let more = item.submenu.map { " ▸ \($0.items.count)" } ?? ""
            DebugTools.log("\(pad)\(tick)\(item.title)\(off)\(more)")
            if let sub = item.submenu { dump(sub.items, depth: depth + 1) }
        }
    }
}
