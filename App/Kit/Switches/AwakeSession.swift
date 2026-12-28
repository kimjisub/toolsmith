import Foundation

/// How long the Mac is kept awake, in minutes; 0 until it is switched off.
public enum AwakeDuration: Int, Codable, CaseIterable, Sendable {
    case forever = 0, quarterHour = 15, halfHour = 30, hour = 60, twoHours = 120, fiveHours = 300

    public func label(locale: Locale = .app) -> String {
        self == .forever ? localized("Until Turned Off", locale: locale) : DurationText.units(minutes: rawValue, allowed: [.hours, .minutes], locale: locale)
    }
}

/// Keeping the Mac awake, from when it was switched on. Saved, so it goes on after the app reopens
/// (an update replaces the app by itself), but not after the Mac restarts.
public struct AwakeSession: Codable, Equatable, Sendable {
    /// nil: until it is switched off.
    public let until: Date?
    /// The Mac's run it belongs to (`kern.bootsessionuuid`).
    public let boot: String

    public init(_ duration: AwakeDuration, from start: Date, boot: String) {
        until = duration == .forever ? nil : start.addingTimeInterval(Double(duration.rawValue) * 60)
        self.boot = boot
    }

    public func isActive(at now: Date, boot: String) -> Bool {
        self.boot == boot && until.map { now < $0 } ?? true
    }
}
