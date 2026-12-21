import Foundation

/// Reads a published calendar (.ics, such as Outlook's "Publish a calendar" link) and works out
/// today's meetings, including repeating ones. Read-only; nothing here goes online.
public enum ICSCalendar {
    /// Outlook blue, sRGB.
    public static let color = (red: 0.06, green: 0.42, blue: 0.74)
    public static let calendarID = "outlook-link"

    // MARK: Links

    /// A pasted calendar link, cleaned up: `webcal://` becomes `https://`. Nil if it isn't a web link.
    public static func link(from text: String) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("webcal://") { s = "https://" + s.dropFirst("webcal://".count) }
        guard !s.contains(where: \.isWhitespace), let url = URL(string: s), url.scheme?.lowercased() == "https",
              let host = url.host, host.contains(".") else { return nil }
        return url
    }

    /// True when the reply looks like a calendar (Outlook answers a removed link with a sign-in page).
    public static func looksLikeCalendar(_ text: String) -> Bool {
        text.prefix(512).contains("BEGIN:VCALENDAR")
    }

    // MARK: Limits

    /// The largest calendar file Notchpad reads. A busy published calendar is well below this.
    public static let maxBytes = 10_000_000

    public enum ReadError: Error, Equatable { case tooLarge, tookTooLong, notACalendar }

    /// Reads a downloaded calendar. Someone else may have written it, so its size and the time spent on it are limited.
    public static func read(_ data: Data, now: Date, calendar: Calendar, timeLimit: TimeInterval = 10) throws -> [EventSummary] {
        guard data.count <= maxBytes else { throw ReadError.tooLarge }
        let text = String(decoding: data, as: UTF8.self)
        guard looksLikeCalendar(text) else { throw ReadError.notACalendar }
        return try events(in: text, now: now, calendar: calendar, deadline: Date().addingTimeInterval(timeLimit))
    }

    private static func check(_ deadline: Date?) throws {
        if let deadline, Date() > deadline { throw ReadError.tookTooLong }
    }

    // MARK: Today's events

    /// Timed and all-day events that touch the local day containing `now`, earliest first.
    public static func events(in text: String, now: Date, calendar: Calendar) -> [EventSummary] {
        (try? events(in: text, now: now, calendar: calendar, deadline: nil)) ?? [] // without a deadline it never throws
    }

    private static func events(in text: String, now: Date, calendar: Calendar, deadline: Date?) throws -> [EventSummary] {
        let parsed = try parse(text, local: calendar.timeZone, deadline: deadline)
        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
        // Occurrences moved or changed one by one: the master must skip them.
        var moved = Set<String>()
        for e in parsed.events { if let rid = e.recurrenceID { moved.insert(key(e.uid, rid)) } }

        var out: [EventSummary] = []
        for e in parsed.events where !e.cancelled {
            try check(deadline)
            for start in occurrences(of: e, from: dayStart, to: dayEnd, local: calendar)
            where e.recurrenceID != nil || !moved.contains(key(e.uid, start)) {
                let end = start.addingTimeInterval(e.duration)
                guard end > dayStart || (e.duration == 0 && start >= dayStart), start < dayEnd else { continue }
                out.append(summary(e, start: start, end: end))
            }
        }
        return out.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    // MARK: Parsing

    struct Event {
        var uid = ""
        var summary = ""
        var location: String?
        var description: String?
        var organizer: String?
        var links: [String] = []
        var start = Date.distantPast
        var timeZone = TimeZone(identifier: "UTC")!
        var isAllDay = false
        var duration: TimeInterval = 0
        var rule: Rule?
        var exdates: [Date] = []
        var recurrenceID: Date?
        var cancelled = false
    }

    struct Parsed {
        var events: [Event]
    }

    struct Property {
        var name: String
        var params: [String: String]
        var value: String
    }

    static func parse(_ text: String, local: TimeZone, deadline: Date? = nil) throws -> Parsed {
        let lines = unfold(text)
        // Time zones first: Outlook names them ("GMT Standard Time") and defines them in VTIMEZONE blocks.
        var zoneOffsets: [String: Int] = [:]
        var currentZone: String?
        var inStandard = false
        for (i, line) in lines.enumerated() {
            if i % 1000 == 0 { try check(deadline) }
            guard let p = property(line) else { continue }
            switch (p.name, p.value.uppercased()) {
            case ("BEGIN", "VTIMEZONE"): currentZone = nil
            case ("TZID", _) where currentZone == nil: currentZone = p.value
            case ("BEGIN", "STANDARD"): inStandard = true
            case ("END", "STANDARD"): inStandard = false
            case ("TZOFFSETTO", _) where inStandard:
                if let zone = currentZone, let seconds = offsetSeconds(p.value) { zoneOffsets[zone] = seconds }
            default: break
            }
        }
        func zone(_ id: String?) -> TimeZone {
            guard let id, !id.isEmpty else { return local }
            return timeZone(named: id) ?? zoneOffsets[id].flatMap(TimeZone.init(secondsFromGMT:)) ?? local
        }

        var events: [Event] = []
        var current: Event?
        var end: (Date, Bool)?
        var duration: TimeInterval?
        var nested = 0 // VALARM and friends inside a VEVENT
        for (i, line) in lines.enumerated() {
            if i % 1000 == 0 { try check(deadline) }
            guard let p = property(line) else { continue }
            if p.name == "BEGIN" {
                if p.value.uppercased() == "VEVENT" { current = Event(); end = nil; duration = nil; nested = 0 }
                else if current != nil { nested += 1 }
                continue
            }
            if p.name == "END" {
                if p.value.uppercased() == "VEVENT", var e = current {
                    if let duration { e.duration = duration }
                    else if let end { e.duration = max(0, end.0.timeIntervalSince(e.start)) }
                    else { e.duration = e.isAllDay ? 86_400 : 0 }
                    if e.start != .distantPast { events.append(e) }
                    current = nil
                } else if current != nil, nested > 0 { nested -= 1 }
                continue
            }
            guard current != nil, nested == 0 else { continue }
            switch p.name {
            case "UID": current!.uid = p.value
            case "SUMMARY": current!.summary = unescape(p.value)
            case "LOCATION": current!.location = nonEmpty(unescape(p.value))
            case "DESCRIPTION": current!.description = nonEmpty(unescape(p.value))
            case "ORGANIZER":
                let cn = p.params["CN"].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
                let mail = p.value.replacingOccurrences(of: "mailto:", with: "", options: .caseInsensitive)
                current!.organizer = nonEmpty(cn ?? "") ?? nonEmpty(mail)
            case "URL", "X-MICROSOFT-SKYPETEAMSMEETINGURL", "X-MICROSOFT-ONLINEMEETINGCONFLINK":
                current!.links.append(p.value)
            case "STATUS": current!.cancelled = p.value.uppercased() == "CANCELLED"
            case "DTSTART":
                let tz = zone(p.params["TZID"])
                if let t = time(p.value, params: p.params, zone: tz, local: local) {
                    current!.start = t.0
                    current!.isAllDay = t.1
                    let allDay = t.1
                    current!.timeZone = allDay ? local : (p.value.hasSuffix("Z") ? TimeZone(identifier: "UTC")! : tz)
                }
            case "DTEND":
                end = time(p.value, params: p.params, zone: zone(p.params["TZID"]), local: local)
            case "DURATION": duration = durationSeconds(p.value)
            case "RRULE": current!.rule = Rule(p.value)
            case "EXDATE":
                let tz = zone(p.params["TZID"])
                for v in p.value.split(separator: ",") {
                    if let t = time(String(v), params: p.params, zone: tz, local: local) { current!.exdates.append(t.0) }
                }
            case "RECURRENCE-ID":
                current!.recurrenceID = time(p.value, params: p.params, zone: zone(p.params["TZID"]), local: local)?.0
            default: break
            }
        }
        return Parsed(events: events)
    }

    /// Joins folded lines (a line starting with a space or tab continues the one before).
    static func unfold(_ text: String) -> [String] {
        var out: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false) {
            if let first = raw.first, first == " " || first == "\t", !out.isEmpty {
                out[out.count - 1] += raw.dropFirst()
            } else if !raw.isEmpty {
                out.append(String(raw))
            }
        }
        return out
    }

    /// `DTSTART;TZID="(UTC+00:00) Dublin, London":20261130T090000` → name, params, value.
    /// A colon inside quotes belongs to the parameter.
    static func property(_ line: String) -> Property? {
        var inQuotes = false
        var split: String.Index?
        for i in line.indices {
            let c = line[i]
            if c == "\"" { inQuotes.toggle() } else if c == ":" && !inQuotes { split = i; break }
        }
        guard let split else { return nil }
        let head = line[..<split]
        let value = String(line[line.index(after: split)...])
        var parts: [String] = []
        var piece = ""
        inQuotes = false
        for c in head {
            if c == "\"" { inQuotes.toggle(); piece.append(c) }
            else if c == ";" && !inQuotes { parts.append(piece); piece = "" }
            else { piece.append(c) }
        }
        parts.append(piece)
        guard let name = parts.first?.uppercased(), !name.isEmpty else { return nil }
        var params: [String: String] = [:]
        for p in parts.dropFirst() {
            let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { params[kv[0].uppercased()] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return Property(name: name, params: params, value: value)
    }

    static func unescape(_ s: String) -> String {
        var out = ""
        var escaping = false
        for c in s {
            if escaping {
                switch c {
                case "n", "N": out.append("\n")
                default: out.append(c)
                }
                escaping = false
            } else if c == "\\" {
                escaping = true
            } else {
                out.append(c)
            }
        }
        return out
    }

    /// `20261130T090000Z`, `20261130T090000` (in `zone`) or `20261130` / VALUE=DATE (all day, local).
    static func time(_ value: String, params: [String: String], zone: TimeZone, local: TimeZone) -> (Date, Bool)? {
        let v = value.trimmingCharacters(in: .whitespaces)
        let digits = v.filter(\.isNumber)
        guard digits.count >= 8, let y = Int(digits.prefix(4)), let mo = Int(digits.dropFirst(4).prefix(2)),
              let d = Int(digits.dropFirst(6).prefix(2)) else { return nil }
        var c = Calendar(identifier: .gregorian)
        if params["VALUE"]?.uppercased() == "DATE" || !v.contains("T") {
            c.timeZone = local
            return c.date(from: DateComponents(year: y, month: mo, day: d)).map { ($0, true) }
        }
        guard digits.count >= 14, let h = Int(digits.dropFirst(8).prefix(2)), let mi = Int(digits.dropFirst(10).prefix(2)),
              let s = Int(digits.dropFirst(12).prefix(2)) else { return nil }
        c.timeZone = v.hasSuffix("Z") ? TimeZone(identifier: "UTC")! : zone
        return c.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s)).map { ($0, false) }
    }

    /// `+0100` / `-0500` → seconds.
    static func offsetSeconds(_ s: String) -> Int? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let sign = t.first, sign == "+" || sign == "-" else { return nil }
        let digits = t.dropFirst()
        guard digits.count >= 4, let h = Int(digits.prefix(2)), let m = Int(digits.dropFirst(2).prefix(2)) else { return nil }
        return (sign == "-" ? -1 : 1) * (h * 3600 + m * 60)
    }

    /// `PT1H30M`, `P1D`, `-PT15M` → seconds.
    static func durationSeconds(_ s: String) -> TimeInterval? {
        var total = 0.0
        var number = ""
        var negative = false
        for c in s.uppercased() {
            switch c {
            case "-": negative = true
            case "+", "P", "T": continue
            case "0"..."9": number.append(c)
            case "W", "D", "H", "M", "S":
                let n = Double(number) ?? 0
                total += n * ["W": 604_800, "D": 86_400, "H": 3600, "M": 60, "S": 1][String(c)]!
                number = ""
            default: return nil
            }
        }
        return negative ? -total : total
    }

    private static func nonEmpty(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func key(_ uid: String, _ date: Date) -> String { "\(uid)|\(Int(date.timeIntervalSince1970))" }

    // MARK: Time zones

    /// IANA names work as they are; Windows names (what Outlook writes) are mapped.
    static func timeZone(named name: String) -> TimeZone? {
        if let tz = TimeZone(identifier: name) { return tz }
        if let iana = windowsZones[name] { return TimeZone(identifier: iana) }
        // "(UTC+01:00) Amsterdam, Berlin, Bern…" style names: match a city.
        for (city, iana) in cityZones where name.contains(city) { return TimeZone(identifier: iana) }
        return nil
    }

    static let windowsZones: [String: String] = [
        "UTC": "UTC", "Coordinated Universal Time": "UTC",
        "GMT Standard Time": "Europe/London", "Greenwich Standard Time": "Atlantic/Reykjavik",
        "W. Europe Standard Time": "Europe/Berlin", "Romance Standard Time": "Europe/Paris",
        "Central Europe Standard Time": "Europe/Budapest", "Central European Standard Time": "Europe/Warsaw",
        "E. Europe Standard Time": "Europe/Chisinau", "FLE Standard Time": "Europe/Kiev",
        "GTB Standard Time": "Europe/Bucharest", "Turkey Standard Time": "Europe/Istanbul",
        "Russian Standard Time": "Europe/Moscow", "Israel Standard Time": "Asia/Jerusalem",
        "South Africa Standard Time": "Africa/Johannesburg", "Egypt Standard Time": "Africa/Cairo",
        "Arab Standard Time": "Asia/Riyadh", "Arabian Standard Time": "Asia/Dubai",
        "India Standard Time": "Asia/Kolkata", "SE Asia Standard Time": "Asia/Bangkok",
        "Singapore Standard Time": "Asia/Singapore", "China Standard Time": "Asia/Shanghai",
        "Tokyo Standard Time": "Asia/Tokyo", "Korea Standard Time": "Asia/Seoul",
        "AUS Eastern Standard Time": "Australia/Sydney", "New Zealand Standard Time": "Pacific/Auckland",
        "Eastern Standard Time": "America/New_York", "Central Standard Time": "America/Chicago",
        "Mountain Standard Time": "America/Denver", "Pacific Standard Time": "America/Los_Angeles",
        "Atlantic Standard Time": "America/Halifax", "E. South America Standard Time": "America/Sao_Paulo",
        "Pakistan Standard Time": "Asia/Karachi", "Iran Standard Time": "Asia/Tehran",
        "Azerbaijan Standard Time": "Asia/Baku", "Georgian Standard Time": "Asia/Tbilisi",
    ]

    static let cityZones: [(String, String)] = [
        ("London", "Europe/London"), ("Dublin", "Europe/Dublin"), ("Lisbon", "Europe/Lisbon"),
        ("Amsterdam", "Europe/Amsterdam"), ("Berlin", "Europe/Berlin"), ("Brussels", "Europe/Brussels"),
        ("Paris", "Europe/Paris"), ("Madrid", "Europe/Madrid"), ("Belgrade", "Europe/Belgrade"),
        ("Prague", "Europe/Prague"), ("Warsaw", "Europe/Warsaw"), ("Athens", "Europe/Athens"),
        ("Helsinki", "Europe/Helsinki"), ("Istanbul", "Europe/Istanbul"), ("Moscow", "Europe/Moscow"),
        ("Eastern Time", "America/New_York"), ("Central Time", "America/Chicago"),
        ("Pacific Time", "America/Los_Angeles"), ("Mountain Time", "America/Denver"),
    ]

    // MARK: Repeating events

    struct Rule {
        enum Freq: String { case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY" }
        var freq: Freq
        var interval = 1
        var until: String?
        var count: Int?
        /// (ordinal or 0, weekday 1 = Sunday … 7 = Saturday)
        var byDay: [(Int, Int)] = []
        var byMonthDay: [Int] = []
        var byMonth: [Int] = []
        var bySetPos: [Int] = []
        var weekStart = 2

        /// Real rules list a handful of days; a made-up file could list millions.
        static let maxListed = 100

        static let weekdays = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]

        init?(_ text: String) {
            var parts: [String: String] = [:]
            for p in text.split(separator: ";") {
                let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { parts[kv[0].uppercased()] = kv[1] }
            }
            guard let f = parts["FREQ"].flatMap({ Freq(rawValue: $0.uppercased()) }) else { return nil }
            freq = f
            interval = max(1, Int(parts["INTERVAL"] ?? "") ?? 1)
            until = parts["UNTIL"]
            count = parts["COUNT"].flatMap { Int($0) }
            byDay = (parts["BYDAY"] ?? "").split(separator: ",").prefix(Self.maxListed).compactMap { item in
                let s = String(item).uppercased()
                guard s.count >= 2, let wd = Self.weekdays[String(s.suffix(2))] else { return nil }
                return (Int(s.dropLast(2)) ?? 0, wd)
            }
            byMonthDay = (parts["BYMONTHDAY"] ?? "").split(separator: ",").prefix(Self.maxListed).compactMap { Int($0) }
            byMonth = (parts["BYMONTH"] ?? "").split(separator: ",").prefix(Self.maxListed).compactMap { Int($0) }
            bySetPos = (parts["BYSETPOS"] ?? "").split(separator: ",").prefix(Self.maxListed).compactMap { Int($0) }
            weekStart = parts["WKST"].flatMap { Self.weekdays[$0.uppercased()] } ?? 2
        }
    }

    /// A repeating event longer than this only counts for its last 31 days, so a made-up file can't ask for years of days.
    static let longestRepeating: TimeInterval = 31 * 86_400

    /// Starts of the event's occurrences that could overlap [from, to).
    static func occurrences(of e: Event, from: Date, to: Date, local: Calendar) -> [Date] {
        guard let rule = e.rule else { return [e.start] }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = e.timeZone
        let first = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: e.start)
        guard let firstDay = cal.date(from: DateComponents(year: first.year, month: first.month, day: first.day)) else { return [] }
        let until = rule.until.flatMap { u -> Date? in
            guard let t = time(u, params: [:], zone: e.timeZone, local: e.timeZone) else { return nil }
            return t.1 ? cal.date(byAdding: .day, value: 1, to: t.0)!.addingTimeInterval(-1) : t.0
        }
        // Candidate days in the event's own time zone around the local day (time zones can shift the date).
        let startDay = cal.startOfDay(for: from.addingTimeInterval(-min(max(e.duration, 0), longestRepeating) - 86_400))
        var out: [Date] = []
        var position: Int? // for COUNT: which occurrence `day` is. Worked out once, then counted on.
        var day = startDay
        while day < to.addingTimeInterval(86_400) {
            defer { day = cal.date(byAdding: .day, value: 1, to: day)! }
            guard day >= firstDay, matches(rule, day: day, first: firstDay, cal: cal) else { continue }
            if let count = rule.count {
                let n = position.map { $0 + 1 } ?? index(of: day, rule: rule, first: firstDay, cal: cal)
                position = n
                if n > count { break }
            }
            var c = cal.dateComponents([.year, .month, .day], from: day)
            c.hour = first.hour; c.minute = first.minute; c.second = first.second
            guard let start = cal.date(from: c) else { continue }
            if let until, start > until { continue }
            if e.exdates.contains(where: { abs($0.timeIntervalSince(start)) < 1 }) { continue }
            out.append(start)
        }
        return out
    }

    /// 1-based position of `day` among the occurrences (for COUNT). Walks day by day, at most ten years.
    static func index(of day: Date, rule: Rule, first: Date, cal: Calendar) -> Int {
        if rule.freq == .daily, rule.byDay.isEmpty, rule.byMonthDay.isEmpty, rule.byMonth.isEmpty {
            return (cal.dateComponents([.day], from: first, to: day).day ?? 0) / rule.interval + 1
        }
        var n = 0
        var d = first
        var steps = 0
        while d <= day && steps < 3700 {
            if matches(rule, day: d, first: first, cal: cal) { n += 1 }
            d = cal.date(byAdding: .day, value: 1, to: d)!
            steps += 1
        }
        return n
    }

    /// Whether the rule fires on `day` (both midnight in the event's time zone), ignoring UNTIL/COUNT/EXDATE.
    static func matches(_ r: Rule, day: Date, first: Date, cal: Calendar) -> Bool {
        let d = cal.dateComponents([.year, .month, .day, .weekday], from: day)
        let f = cal.dateComponents([.year, .month, .day, .weekday], from: first)
        guard let y = d.year, let m = d.month, let dd = d.day, let wd = d.weekday,
              let fy = f.year, let fm = f.month, let fd = f.day, let fwd = f.weekday else { return false }
        if !r.byMonth.isEmpty && !r.byMonth.contains(m) { return false }
        switch r.freq {
        case .daily:
            let days = cal.dateComponents([.day], from: first, to: day).day ?? 0
            guard days % r.interval == 0 else { return false }
            if !r.byDay.isEmpty && !r.byDay.contains(where: { $0.1 == wd }) { return false }
            if !r.byMonthDay.isEmpty { return monthDayMatches(r.byMonthDay, day: dd, in: day, cal: cal) }
            return true
        case .weekly:
            let days = r.byDay.isEmpty ? [fwd] : r.byDay.map(\.1)
            guard days.contains(wd) else { return false }
            func weekStart(_ x: Date, _ weekday: Int) -> Date {
                cal.date(byAdding: .day, value: -((weekday - r.weekStart + 7) % 7), to: x)!
            }
            let weeks = (cal.dateComponents([.day], from: weekStart(first, fwd), to: weekStart(day, wd)).day ?? 0) / 7
            return weeks % r.interval == 0
        case .monthly:
            let months = (y * 12 + m) - (fy * 12 + fm)
            guard months >= 0, months % r.interval == 0 else { return false }
            return dayInMonthMatches(r, day: dd, weekday: wd, date: day, defaultDay: fd, cal: cal)
        case .yearly:
            guard (y - fy) % r.interval == 0 else { return false }
            if r.byMonth.isEmpty && m != fm { return false }
            return dayInMonthMatches(r, day: dd, weekday: wd, date: day, defaultDay: fd, cal: cal)
        }
    }

    private static func monthDayMatches(_ list: [Int], day: Int, in date: Date, cal: Calendar) -> Bool {
        let length = cal.range(of: .day, in: .month, for: date)?.count ?? 31
        return list.contains { $0 > 0 ? $0 == day : length + $0 + 1 == day }
    }

    /// BYMONTHDAY, or BYDAY with ordinals ("2TU", "-1FR") and BYSETPOS, or the first event's day of the month.
    private static func dayInMonthMatches(_ r: Rule, day: Int, weekday: Int, date: Date, defaultDay: Int,
                                          cal: Calendar) -> Bool {
        if !r.byMonthDay.isEmpty { return monthDayMatches(r.byMonthDay, day: day, in: date, cal: cal) }
        guard !r.byDay.isEmpty else { return day == defaultDay }
        let length = cal.range(of: .day, in: .month, for: date)?.count ?? 31
        // Weekday of the 1st, then every day of the month that BYDAY picks.
        let firstWeekday = ((weekday - (day - 1)) % 7 + 7 - 1) % 7 + 1
        var picked: [Int] = []
        for n in 1...length {
            let wd = (firstWeekday - 1 + n - 1) % 7 + 1
            let nth = (n - 1) / 7 + 1
            let nthFromEnd = -((length - n) / 7 + 1)
            if r.byDay.contains(where: { $0.1 == wd && ($0.0 == 0 || $0.0 == nth || $0.0 == nthFromEnd) }) {
                picked.append(n)
            }
        }
        if !r.bySetPos.isEmpty {
            picked = r.bySetPos.compactMap { pos in
                let i = pos > 0 ? pos - 1 : picked.count + pos
                return picked.indices.contains(i) ? picked[i] : nil
            }
        }
        return picked.contains(day)
    }

    // MARK: Output

    static func summary(_ e: Event, start: Date, end: Date) -> EventSummary {
        let join = MeetingLink.find(in: e.links + [e.location, e.description])
        return EventSummary(id: "ics:\(e.uid)|\(Int(start.timeIntervalSince1970))",
                            title: e.summary.isEmpty ? "(No title)" : e.summary,
                            start: start, end: end, isAllDay: e.isAllDay,
                            red: color.red, green: color.green, blue: color.blue,
                            calendarID: calendarID, isEditable: false, meetingURL: join,
                            location: e.location, organizer: e.organizer, notes: e.description.map(cleanNotes))
    }

    /// Meeting notes without Teams' "Join the meeting now / Meeting ID / Passcode" block.
    public static func cleanNotes(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        if text.contains("Microsoft Teams"),
           let cut = lines.firstIndex(where: { $0.filter { $0 == "_" }.count >= 10 }) {
            lines = Array(lines[..<cut])
        }
        let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(joined.prefix(2000))
    }
}
