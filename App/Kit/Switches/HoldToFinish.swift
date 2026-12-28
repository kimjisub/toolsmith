import Foundation

/// A key that acts only when held: a cloth over the keyboard presses keys, but does not stay on one.
public struct HoldToFinish: Equatable, Sendable {
    public static let seconds: Double = 2
    private var pressedAt: Date?

    public init() {}

    /// Repeats of a key already down do not start it over.
    public mutating func press(at now: Date) { if pressedAt == nil { pressedAt = now } }
    public mutating func release() { pressedAt = nil }
    /// 0 (not held) to 1 (held long enough).
    public func progress(at now: Date) -> Double {
        pressedAt.map { min(max(now.timeIntervalSince($0) / Self.seconds, 0), 1) } ?? 0
    }
}
