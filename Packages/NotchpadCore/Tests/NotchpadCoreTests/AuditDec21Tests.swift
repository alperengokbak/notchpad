import Foundation
import Testing
@testable import NotchpadCore

// Fixes from the security audit of 21 December 2026.

private var utcCalendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

private func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 8) -> Date {
    utcCalendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h))!
}

private func ics(_ events: [String]) -> String {
    "BEGIN:VCALENDAR\r\n" + events.enumerated().map {
        "BEGIN:VEVENT\r\nUID:\($0)\r\nSUMMARY:e\($0)\r\n\($1)\r\nEND:VEVENT\r\n"
    }.joined() + "END:VCALENDAR\r\n"
}

private func titles(_ event: String, now: Date) -> [String] {
    ICSCalendar.events(in: ics([event]), now: now, calendar: utcCalendar).map(\.title)
}

@Test func aLongCountedEventIsReadQuickly() {
    let started = Date()
    let long = "DTSTART:20170101T090000Z\r\nDTEND:20261222T100000Z\r\nRRULE:FREQ=DAILY;COUNT=9000"
    _ = ICSCalendar.events(in: ics([long]), now: at(2026, 12, 21), calendar: utcCalendar)
    #expect(Date().timeIntervalSince(started) < 1) // it took 19 seconds
}

@Test func countStillEndsOnTheRightDay() {
    let daily = "DTSTART:20261201T090000Z\r\nDTEND:20261201T100000Z\r\nRRULE:FREQ=DAILY;COUNT=5"
    #expect(titles(daily, now: at(2026, 12, 5)) == ["e0"])
    #expect(titles(daily, now: at(2026, 12, 6)).isEmpty)
    let everyThird = "DTSTART:20261201T090000Z\r\nDTEND:20261201T100000Z\r\nRRULE:FREQ=DAILY;INTERVAL=3;COUNT=3"
    #expect(titles(everyThird, now: at(2026, 12, 7)) == ["e0"])
    #expect(titles(everyThird, now: at(2026, 12, 8)).isEmpty)
    #expect(titles(everyThird, now: at(2026, 12, 10)).isEmpty)
    // Tue 1, Thu 3, Tue 8, Thu 10
    let weekly = "DTSTART:20261201T090000Z\r\nDTEND:20261201T100000Z\r\nRRULE:FREQ=WEEKLY;BYDAY=TU,TH;COUNT=4"
    #expect(titles(weekly, now: at(2026, 12, 10)) == ["e0"])
    #expect(titles(weekly, now: at(2026, 12, 15)).isEmpty)
    // A skipped day still uses up one of the count.
    let skipped = "DTSTART:20261201T090000Z\r\nDTEND:20261201T100000Z\r\nRRULE:FREQ=DAILY;COUNT=3\r\nEXDATE:20261202T090000Z"
    #expect(titles(skipped, now: at(2026, 12, 2)).isEmpty)
    #expect(titles(skipped, now: at(2026, 12, 3)) == ["e0"])
    #expect(titles(skipped, now: at(2026, 12, 4)).isEmpty)
    // The last meeting runs over midnight.
    let overnight = "DTSTART:20261201T220000Z\r\nDTEND:20261202T020000Z\r\nRRULE:FREQ=DAILY;COUNT=2"
    #expect(titles(overnight, now: at(2026, 12, 3, 1)) == ["e0"])
    #expect(titles(overnight, now: at(2026, 12, 4, 1)).isEmpty)
}

@Test func readRefusesHugeFilesAndGivesUpInTime() throws {
    let small = Data(ics(["DTSTART:20261221T090000Z\r\nDTEND:20261221T100000Z"]).utf8)
    #expect(try ICSCalendar.read(small, now: at(2026, 12, 21), calendar: utcCalendar).count == 1)
    #expect(throws: ICSCalendar.ReadError.tooLarge) {
        try ICSCalendar.read(Data(count: ICSCalendar.maxBytes + 1), now: at(2026, 12, 21), calendar: utcCalendar)
    }
    let many = Data(ics(Array(repeating: "DTSTART:20170101T090000Z\r\nDTEND:20170101T100000Z\r\nRRULE:FREQ=WEEKLY;COUNT=9000", count: 5000)).utf8)
    let started = Date()
    #expect(throws: ICSCalendar.ReadError.tookTooLong) {
        try ICSCalendar.read(many, now: at(2026, 12, 20), calendar: utcCalendar, timeLimit: 0.2)
    }
    #expect(Date().timeIntervalSince(started) < 3)
    #expect(throws: ICSCalendar.ReadError.notACalendar) {
        try ICSCalendar.read(Data("<html>".utf8), now: at(2026, 12, 21), calendar: utcCalendar)
    }
}

@Test func meetingLinksAlwaysUseHTTPS() {
    #expect(MeetingLink.find(in: ["http://zoom.us/j/1?pwd=a"])?.absoluteString == "https://zoom.us/j/1?pwd=a")
    #expect(MeetingLink.find(in: ["zoom.us/j/1"])?.scheme == "https")
    #expect(MeetingLink.find(in: ["http://zoom.us.evil.example/j/1", "https://zoom.us@evil.example/j/1"]) == nil)
}

@Test func coversComeOverHTTPSOnly() {
    #expect(CoverLink.isAllowed(URL(string: "https://i.scdn.co/image/abc")!))
    #expect(!CoverLink.isAllowed(URL(string: "http://i.scdn.co/image/abc")!))
    #expect(!CoverLink.isAllowed(URL(fileURLWithPath: "/etc/hosts")))
}

@Test func onlyPicturesAndRecordingsCountAsScreenshots() {
    for name in ["Screenshot 1.png", "a.JPG", "b.heic", "c.pdf", "Recording.mov"] {
        #expect(ScreenshotFile.accepts(path: "/Users/x/Desktop/" + name), "\(name)")
    }
    for name in ["Screenshot.command", "Screenshot.png.app", "run.sh", "Screenshot", "a.html"] {
        #expect(!ScreenshotFile.accepts(path: "/Users/x/Desktop/" + name), "\(name)")
    }
}

@Test func morePasswordManagersAreSkipped() {
    for app in ["com.dashlane.dashlanephonefinal", "me.proton.pass.electron", "in.sinew.Enpass-Desktop"] {
        #expect(ClipboardHistory.shouldSkip(types: ["public.utf8-plain-text"], frontApp: app), "\(app)")
    }
}
