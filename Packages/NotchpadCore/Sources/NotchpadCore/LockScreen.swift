import Foundation

/// The Lock Screen settings Notchpad shows: how long until the display turns off (battery / power adapter, from
/// `pmset`) and the delay before a password is needed (read only, from `sysadminctl`).
public enum LockScreen {
    public enum Source: String, Sendable { case battery, power }

    /// Minutes until the display turns off (0 = never). nil = this Mac has no such source (a desktop has no battery).
    public struct DisplaySleep: Equatable, Sendable {
        public var battery: Int?
        public var power: Int?
        public init(battery: Int?, power: Int?) { self.battery = battery; self.power = power }
    }

    public enum PasswordDelay: Equatable, Sendable {
        case immediate, never, seconds(Int)
    }

    /// `pmset -g custom` output: the `displaysleep` line under "Battery Power:" and under "AC Power:".
    public static func parseDisplaySleep(_ pmset: String) -> DisplaySleep {
        var section: Source?
        var result = DisplaySleep(battery: nil, power: nil)
        for raw in pmset.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Battery Power") { section = .battery; continue }
            if line.hasPrefix("AC Power") { section = .power; continue }
            guard let section, line.hasPrefix("displaysleep") else { continue }
            let value = line.dropFirst("displaysleep".count).trimmingCharacters(in: .whitespaces).split(separator: " ").first
            guard let value, let minutes = Int(value) else { continue }
            if section == .battery { result.battery = minutes } else { result.power = minutes }
        }
        return result
    }

    /// `sysadminctl -screenLock status` prints e.g. "screenLock delay is immediate", "... is off" or "... is 300 seconds".
    public static func parsePasswordDelay(_ text: String) -> PasswordDelay? {
        guard let range = text.range(of: "screenLock delay is ") else { return nil }
        let rest = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if rest.hasPrefix("immediate") { return .immediate }
        if rest.hasPrefix("off") || rest.hasPrefix("never") { return .never }
        let digits = rest.prefix { $0.isNumber }
        guard let n = Int(digits) else { return nil }
        if rest.dropFirst(digits.count).contains("min") { return .seconds(n * 60) }
        return .seconds(n)
    }

    public static func label(forPassword delay: PasswordDelay) -> String {
        switch delay {
        case .immediate: return "Immediately"
        case .never: return "Never"
        case .seconds(let s): return s % 60 == 0 && s >= 60 ? label(minutes: s / 60) : "After \(s) seconds"
        }
    }

    public static let minuteChoices = [1, 2, 3, 5, 10, 15, 30, 60, 120, 180, 0]

    /// Choices for the menu: ours, plus the current value when it isn't one of them. "Never" (0) stays last.
    public static func choices(current: Int?) -> [Int] {
        var list = minuteChoices
        if let current, !list.contains(current) {
            list.append(current)
            list = list.filter { $0 != 0 }.sorted() + [0]
        }
        return list
    }

    public static func label(minutes: Int) -> String {
        switch minutes {
        case 0: return "Never"
        case 1: return "1 minute"
        case 2..<60: return "\(minutes) minutes"
        case 60: return "1 hour"
        default:
            return minutes % 60 == 0 ? "\(minutes / 60) hours" : "\(minutes) minutes"
        }
    }

    /// The only shell command Notchpad runs as administrator. Built from a source and whole minutes (0...1440) only.
    public static func setDisplaySleepCommand(_ source: Source, minutes: Int) -> String? {
        guard (0...1440).contains(minutes) else { return nil }
        return "/usr/bin/pmset \(source == .battery ? "-b" : "-c") displaysleep \(minutes)"
    }

    public static let systemSettingsURL = "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension"
}
