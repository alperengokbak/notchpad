import Foundation

/// What the Outlook widget shows above its meetings.
public enum OutlookStatus: Equatable, Sendable {
    /// No calendar link yet: the widget shows its setup.
    case notSet
    case loading
    case ok(Date)
    /// Shown in orange; meetings from the last good update stay on screen.
    case failed(String)
}
