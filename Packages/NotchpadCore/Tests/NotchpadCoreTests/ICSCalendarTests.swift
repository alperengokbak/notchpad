import Foundation
import Testing
@testable import NotchpadCore

private var london: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/London")!
    return c
}

private func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

/// Monday 30 November 2026, 08:00 in London (GMT, so UTC = London time).
private let monday = utc(2026, 11, 30, 8, 0)

/// Wraps VEVENTs the way Exchange publishes them, with CRLF line ends and its VTIMEZONE blocks.
private func calendar(_ events: String) -> String {
    """
    BEGIN:VCALENDAR
    METHOD:PUBLISH
    PRODID:Microsoft Exchange Server 2010
    VERSION:2.0
    X-WR-CALNAME:Calendar
    BEGIN:VTIMEZONE
    TZID:GMT Standard Time
    BEGIN:STANDARD
    DTSTART:16010101T020000
    TZOFFSETFROM:+0100
    TZOFFSETTO:+0000
    RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10
    END:STANDARD
    BEGIN:DAYLIGHT
    DTSTART:16010101T010000
    TZOFFSETFROM:+0000
    TZOFFSETTO:+0100
    RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3
    END:DAYLIGHT
    END:VTIMEZONE
    BEGIN:VTIMEZONE
    TZID:Custom Made Up Zone
    BEGIN:STANDARD
    DTSTART:16010101T000000
    TZOFFSETFROM:+0300
    TZOFFSETTO:+0300
    END:STANDARD
    END:VTIMEZONE
    \(events)
    END:VCALENDAR
    """.replacingOccurrences(of: "\n", with: "\r\n")
}

private func titles(_ ics: String, now: Date = monday) -> [String] {
    ICSCalendar.events(in: calendar(ics), now: now, calendar: london).map(\.title)
}

@Test func singleMeetingWithDetailsTeamsLinkAndFoldedLines() throws {
    let ics = """
    BEGIN:VEVENT
    UID:040000008200E00074C5B7101A82E0080000000001
    SUMMARY;LANGUAGE=en-GB:Sprint planning
    DTSTART;TZID=GMT Standard Time:20261130T100000
    DTEND;TZID=GMT Standard Time:20261130T110000
    LOCATION;LANGUAGE=en-GB:Microsoft Teams Meeting
    ORGANIZER;CN=Jane Smith:mailto:jane.smith@example.com
    DESCRIPTION;LANGUAGE=en-GB:Agenda: review the backlog\\, pick goals.\\n\\n______
     __________________________________________________________________________\\nM
     icrosoft Teams meeting\\nJoin on your computer\\, mobile app or room device\\nC
     lick here to join the meeting<https://teams.microsoft.com/l/meetup-join/19%3a
     meeting_abc%40thread.v2/0>\\nMeeting ID: 123 456 789\\n
    X-MICROSOFT-CDO-BUSYSTATUS:BUSY
    BEGIN:VALARM
    DESCRIPTION:REMINDER
    TRIGGER;RELATED=START:-PT15M
    ACTION:DISPLAY
    END:VALARM
    END:VEVENT
    """
    let events = ICSCalendar.events(in: calendar(ics), now: monday, calendar: london)
    let e = try #require(events.first)
    #expect(events.count == 1)
    #expect(e.title == "Sprint planning")
    #expect(e.start == utc(2026, 11, 30, 10, 0) && e.end == utc(2026, 11, 30, 11, 0))
    #expect(e.location == "Microsoft Teams Meeting")
    #expect(e.organizer == "Jane Smith")
    #expect(e.notes == "Agenda: review the backlog, pick goals.")
    #expect(e.meetingURL?.host == "teams.microsoft.com")
    #expect(e.isEditable == false && e.calendarID == ICSCalendar.calendarID)
}

@Test func otherDaysAndCancelledEventsAreLeftOut() {
    let ics = """
    BEGIN:VEVENT
    UID:a
    SUMMARY:Tomorrow
    DTSTART;TZID=GMT Standard Time:20261201T100000
    DTEND;TZID=GMT Standard Time:20261201T110000
    END:VEVENT
    BEGIN:VEVENT
    UID:b
    SUMMARY:Cancelled
    STATUS:CANCELLED
    DTSTART;TZID=GMT Standard Time:20261130T120000
    DTEND;TZID=GMT Standard Time:20261130T130000
    END:VEVENT
    BEGIN:VEVENT
    UID:c
    SUMMARY:Today in UTC
    DTSTART:20261130T140000Z
    DTEND:20261130T150000Z
    END:VEVENT
    """
    #expect(titles(ics) == ["Today in UTC"])
}

@Test func windowsAndQuotedZoneNamesAreConverted() throws {
    let ics = """
    BEGIN:VEVENT
    UID:berlin
    SUMMARY:Berlin call
    DTSTART;TZID=W. Europe Standard Time:20261130T150000
    DTEND;TZID=W. Europe Standard Time:20261130T160000
    END:VEVENT
    BEGIN:VEVENT
    UID:quoted
    SUMMARY:Quoted zone
    DTSTART;TZID="(UTC+01:00) Amsterdam, Berlin, Bern, Rome":20261130T170000
    DTEND;TZID="(UTC+01:00) Amsterdam, Berlin, Bern, Rome":20261130T173000
    END:VEVENT
    BEGIN:VEVENT
    UID:custom
    SUMMARY:Custom zone
    DTSTART;TZID=Custom Made Up Zone:20261130T130000
    DTEND;TZID=Custom Made Up Zone:20261130T140000
    END:VEVENT
    """
    let events = ICSCalendar.events(in: calendar(ics), now: monday, calendar: london)
    #expect(events.first { $0.title == "Berlin call" }?.start == utc(2026, 11, 30, 14, 0))
    #expect(events.first { $0.title == "Quoted zone" }?.start == utc(2026, 11, 30, 16, 0))
    #expect(events.first { $0.title == "Custom zone" }?.start == utc(2026, 11, 30, 10, 0))
}

@Test func weekdayStandUpRepeatsSkipsExceptionsAndHonoursMoves() {
    let standUp = """
    BEGIN:VEVENT
    UID:standup
    SUMMARY:Stand-up
    RRULE:FREQ=WEEKLY;UNTIL=20270301T090000Z;INTERVAL=1;BYDAY=MO,TU,WE,TH,FR;WKST=MO
    EXDATE;TZID=GMT Standard Time:20261202T090000
    DTSTART;TZID=GMT Standard Time:20261102T090000
    DTEND;TZID=GMT Standard Time:20261102T091500
    END:VEVENT
    BEGIN:VEVENT
    UID:standup
    RECURRENCE-ID;TZID=GMT Standard Time:20261203T090000
    SUMMARY:Stand-up (moved)
    DTSTART;TZID=GMT Standard Time:20261203T150000
    DTEND;TZID=GMT Standard Time:20261203T151500
    END:VEVENT
    """
    #expect(titles(standUp) == ["Stand-up"])                                  // Monday
    #expect(titles(standUp, now: utc(2026, 12, 2, 8, 0)).isEmpty)             // Wednesday: EXDATE
    #expect(titles(standUp, now: utc(2026, 12, 3, 8, 0)) == ["Stand-up (moved)"]) // Thursday: moved, once
    #expect(titles(standUp, now: utc(2026, 12, 5, 8, 0)).isEmpty)             // Saturday
    #expect(titles(standUp, now: utc(2027, 3, 2, 8, 0)).isEmpty)              // after UNTIL
    let starts = ICSCalendar.events(in: calendar(standUp), now: utc(2026, 12, 3, 8, 0), calendar: london).map(\.start)
    #expect(starts == [utc(2026, 12, 3, 15, 0)])
}

@Test func everyOtherWeekRespectsTheInterval() {
    let ics = """
    BEGIN:VEVENT
    UID:fortnight
    SUMMARY:One-to-one
    RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO;WKST=MO
    DTSTART;TZID=GMT Standard Time:20261116T130000
    DTEND;TZID=GMT Standard Time:20261116T133000
    END:VEVENT
    """
    #expect(titles(ics) == ["One-to-one"])                          // 30 Nov: two weeks after 16 Nov
    #expect(titles(ics, now: utc(2026, 11, 23, 8, 0)).isEmpty)     // 23 Nov: off week
    #expect(titles(ics, now: utc(2026, 11, 9, 8, 0)).isEmpty)      // before it started
}

@Test func monthlyLastWeekdayAndNthWeekdayAndCount() {
    let lastFriday = """
    BEGIN:VEVENT
    UID:retro
    SUMMARY:Retro
    RRULE:FREQ=MONTHLY;INTERVAL=1;BYDAY=-1FR
    DTSTART;TZID=GMT Standard Time:20260925T160000
    DTEND;TZID=GMT Standard Time:20260925T170000
    END:VEVENT
    """
    #expect(titles(lastFriday, now: utc(2026, 11, 27, 8, 0)) == ["Retro"])   // last Friday of November
    #expect(titles(lastFriday, now: utc(2026, 11, 20, 8, 0)).isEmpty)
    let lastWorkday = """
    BEGIN:VEVENT
    UID:payday
    SUMMARY:Timesheets
    RRULE:FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1
    DTSTART;TZID=GMT Standard Time:20261030T090000
    DTEND;TZID=GMT Standard Time:20261030T093000
    END:VEVENT
    """
    #expect(titles(lastWorkday) == ["Timesheets"])                             // Mon 30 Nov is the last workday
    #expect(titles(lastWorkday, now: utc(2026, 11, 27, 8, 0)).isEmpty)
    let secondTuesdayThreeTimes = """
    BEGIN:VEVENT
    UID:board
    SUMMARY:Board
    RRULE:FREQ=MONTHLY;BYDAY=2TU;COUNT=3
    DTSTART;TZID=GMT Standard Time:20260908T100000
    DTEND;TZID=GMT Standard Time:20260908T110000
    END:VEVENT
    """
    #expect(titles(secondTuesdayThreeTimes, now: utc(2026, 11, 10, 8, 0)) == ["Board"]) // 3rd time
    #expect(titles(secondTuesdayThreeTimes, now: utc(2026, 12, 8, 8, 0)).isEmpty)     // COUNT used up
}

@Test func dailyYearlyAndAllDay() {
    let ics = """
    BEGIN:VEVENT
    UID:daily
    SUMMARY:Every 3 days
    RRULE:FREQ=DAILY;INTERVAL=3
    DTSTART;TZID=GMT Standard Time:20261124T080000
    DTEND;TZID=GMT Standard Time:20261124T081000
    END:VEVENT
    BEGIN:VEVENT
    UID:bday
    SUMMARY:Anniversary
    RRULE:FREQ=YEARLY
    DTSTART;VALUE=DATE:20241130
    DTEND;VALUE=DATE:20241201
    END:VEVENT
    """
    let events = ICSCalendar.events(in: calendar(ics), now: monday, calendar: london)
    #expect(Set(events.map(\.title)) == ["Every 3 days", "Anniversary"])
    #expect(events.first { $0.title == "Anniversary" }?.isAllDay == true)
    #expect(titles(ics, now: utc(2026, 12, 1, 8, 0)).isEmpty)
}

@Test func durationInsteadOfEnd() throws {
    let ics = """
    BEGIN:VEVENT
    UID:d
    SUMMARY:Ninety minutes
    DTSTART:20261130T120000Z
    DURATION:PT1H30M
    END:VEVENT
    """
    let e = try #require(ICSCalendar.events(in: calendar(ics), now: monday, calendar: london).first)
    #expect(e.end == utc(2026, 11, 30, 13, 30))
}

@Test func pastedLinksAreCleanedUp() {
    #expect(ICSCalendar.link(from: "  webcal://outlook.office365.com/owa/calendar/x/y/calendar.ics\n")?.absoluteString
            == "https://outlook.office365.com/owa/calendar/x/y/calendar.ics")
    #expect(ICSCalendar.link(from: "https://outlook.live.com/owa/calendar/a/b/calendar.ics") != nil)
    #expect(ICSCalendar.link(from: "http://insecure.example.com/cal.ics") == nil)
    #expect(ICSCalendar.link(from: "Hello there") == nil)
    #expect(ICSCalendar.link(from: "https://a b.com/x") == nil)
}

@Test func signInPagesAreNotCalendars() {
    #expect(ICSCalendar.looksLikeCalendar(calendar("")))
    #expect(!ICSCalendar.looksLikeCalendar("<!DOCTYPE html><html>Sign in</html>"))
}

@Test func notesWithoutTeamsBoilerplateStayWhole() {
    #expect(ICSCalendar.cleanNotes("Bring the slides.\n\n____________\nNot Teams") == "Bring the slides.\n\n____________\nNot Teams")
}
