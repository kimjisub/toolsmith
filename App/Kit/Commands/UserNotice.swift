import Foundation

/// How a one-line notice reads at a glance: what was asked for is done, something to know, something
/// went wrong, or work that is still going on.
public enum NoticeTone: Equatable, Sendable {
    case done, info, problem
    /// Stays until the next notice says how it ended.
    case working
}

/// One line shown for a moment where the launcher appears.
public struct UserNotice: Equatable, Sendable {
    public let text: String
    public let tone: NoticeTone

    public init(_ text: String, tone: NoticeTone) {
        self.text = text
        self.tone = tone
    }

    /// How long it stays up: long enough to read, a little longer when something went wrong.
    /// nil while the work it speaks of goes on.
    public var seconds: Double? {
        let reading = Double(text.count) * 0.06
        switch tone {
        case .done: return min(max(1.6, 0.8 + reading), 6)
        case .info, .problem: return min(max(2.6, 1.4 + reading), 9)
        case .working: return nil
        }
    }
}
