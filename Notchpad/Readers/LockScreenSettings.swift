import AppKit
import NotchpadCore

/// Reads and changes the Lock Screen settings. Reading is instant and needs no permission. Changing the display-off
/// times goes through macOS's own administrator password dialog (named after Notchpad), one fixed pmset command each time.
/// "Require password" is read only: macOS asks for the user's login password to change it, which Notchpad never handles.
enum LockScreenSettings {
    struct Snapshot {
        let displaySleep: LockScreen.DisplaySleep
        let passwordDelay: LockScreen.PasswordDelay?
    }

    static func read() -> Snapshot {
        let pmset = run("/usr/bin/pmset", ["-g", "custom"])
        let lock = run("/usr/sbin/sysadminctl", ["-screenLock", "status"])  // prints on stderr
        return Snapshot(displaySleep: LockScreen.parseDisplaySleep(pmset), passwordDelay: LockScreen.parsePasswordDelay(lock))
    }

    static func setDisplaySleep(_ source: LockScreen.Source, minutes: Int) {
        guard let command = LockScreen.setDisplaySleepCommand(source, minutes: minutes) else { return }
        let script = "do shell script \"\(command)\" with administrator privileges"
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: script)?.executeAndReturnError(&error)
            guard let error else { return }
            if (error[NSAppleScript.errorNumber] as? Int) == -128 { return }  // he cancelled the password dialog: nothing changed
            DebugTools.log("lock screen change failed: \(error[NSAppleScript.errorNumber] ?? "?")")
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Couldn't change the setting"
                alert.informativeText = "macOS did not accept the change. You can set it in System Settings → Lock Screen."
                alert.runModal()
            }
        }
    }

    static func openSystemSettings() {
        if let url = URL(string: LockScreen.systemSettingsURL) { NSWorkspace.shared.open(url) }
    }

    /// Output of a tool, stdout and stderr together, or "" if it fails or takes over 3 seconds.
    private static func run(_ path: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return "" }
        if done.wait(timeout: .now() + 3) == .timedOut { process.terminate(); return "" }
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }
}
