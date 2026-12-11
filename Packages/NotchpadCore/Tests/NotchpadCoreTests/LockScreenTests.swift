import Testing
@testable import NotchpadCore

@Suite struct LockScreenTests {
    let both = """
    Battery Power:
     lowpowermode         0
     displaysleep         5
     sleep                1
    AC Power:
     displaysleep         10
     womp                 1
    """

    @Test func readsBothSources() {
        #expect(LockScreen.parseDisplaySleep(both) == .init(battery: 5, power: 10))
    }

    @Test func aDesktopHasNoBattery() {
        let desktop = "AC Power:\n displaysleep         15\n sleep 0\n"
        #expect(LockScreen.parseDisplaySleep(desktop) == .init(battery: nil, power: 15))
    }

    @Test func neverIsZero() {
        #expect(LockScreen.parseDisplaySleep("Battery Power:\n displaysleep 0\nAC Power:\n displaysleep 0\n") == .init(battery: 0, power: 0))
    }

    @Test func passwordDelayFormats() {
        #expect(LockScreen.parsePasswordDelay("2026-12-11 22:46:49.181 sysadminctl[59138:13695442] screenLock delay is immediate") == .immediate)
        #expect(LockScreen.parsePasswordDelay("screenLock delay is off") == .never)
        #expect(LockScreen.parsePasswordDelay("screenLock delay is 300 seconds") == .seconds(300))
        #expect(LockScreen.parsePasswordDelay("screenLock delay is 5 minutes") == .seconds(300))
        #expect(LockScreen.parsePasswordDelay("nothing useful") == nil)
    }

    @Test func labels() {
        #expect(LockScreen.label(forPassword: .immediate) == "Immediately")
        #expect(LockScreen.label(forPassword: .seconds(300)) == "5 minutes")
        #expect(LockScreen.label(forPassword: .seconds(5)) == "After 5 seconds")
        #expect(LockScreen.label(minutes: 1) == "1 minute")
        #expect(LockScreen.label(minutes: 60) == "1 hour")
        #expect(LockScreen.label(minutes: 120) == "2 hours")
        #expect(LockScreen.label(minutes: 0) == "Never")
    }

    @Test func currentValueIsAddedAndNeverStaysLast() {
        #expect(LockScreen.choices(current: 5) == LockScreen.minuteChoices)
        let odd = LockScreen.choices(current: 7)
        #expect(odd.contains(7) && odd.last == 0 && odd.firstIndex(of: 7)! < odd.firstIndex(of: 10)!)
    }

    @Test func commandsOnlyFromWholeMinutes() {
        #expect(LockScreen.setDisplaySleepCommand(.battery, minutes: 5) == "/usr/bin/pmset -b displaysleep 5")
        #expect(LockScreen.setDisplaySleepCommand(.power, minutes: 0) == "/usr/bin/pmset -c displaysleep 0")
        #expect(LockScreen.setDisplaySleepCommand(.power, minutes: -1) == nil)
        #expect(LockScreen.setDisplaySleepCommand(.power, minutes: 5000) == nil)
    }
}
