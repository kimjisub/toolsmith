import Foundation

/// `toolsmith shelf …`: parsing and the report are pure; the app runs them on the same shelf the
/// screen shows.
public enum ShelfCommand: Equatable, Sendable {
    case list
    /// Paths as given; the app makes them absolute against `directory` (the caller's working directory).
    case add([String])
    case addText(String)
    /// An entry by its number in `shelf list` (1 is the newest) or the start of its id.
    case remove(String)
    case clear(all: Bool)
    case show
    case hide

    public static let usage = """
    Usage: toolsmith shelf <command> [--json]

      list                      What is on the shelf, newest first (also plain "shelf")
      add <path>...             Put files or folders on the shelf (several at once make one stack)
      text <text>               Put a piece of text on the shelf
      remove <number|id>        Take an entry off (numbers as in "shelf list")
      clear [--all]             Take everything off except pinned entries (--all: pinned too)
      show / hide               Bring the shelf out at the screen's edge, or put it away
    """

    public enum ParseError: Error, Equatable {
        case usage(String)
    }

    public static func parse(_ words: [String]) throws -> ShelfCommand {
        guard let verb = words.first?.lowercased() else { return .list }
        let rest = Array(words.dropFirst())
        switch verb {
        case "list":
            guard rest.isEmpty else { throw ParseError.usage("list takes no value") }
            return .list
        case "add":
            guard !rest.isEmpty else { throw ParseError.usage("add needs at least one path") }
            return .add(rest)
        case "text":
            let text = rest.joined(separator: " ")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ParseError.usage("text needs some text") }
            return .addText(text)
        case "remove":
            guard rest.count == 1 else { throw ParseError.usage("remove takes one number or id") }
            return .remove(rest[0])
        case "clear":
            switch rest {
            case []: return .clear(all: false)
            case ["--all"]: return .clear(all: true)
            default: throw ParseError.usage("clear takes only --all")
            }
        case "show", "hide":
            guard rest.isEmpty else { throw ParseError.usage("\(verb) takes no value") }
            return verb == "show" ? .show : .hide
        default:
            throw ParseError.usage("Unknown shelf command: \(verb)")
        }
    }

    /// The entry a `remove` means, or nil.
    public static func entry(_ reference: String, in contents: DropShelfContents) -> ShelfEntry? {
        if let number = Int(reference), contents.entries.indices.contains(number - 1) {
            return contents.entries[number - 1]
        }
        // Otherwise the start of an id, which may itself be all digits ("575222…"). At least four
        // characters, so a number past the end is not taken as an id that happens to start with it.
        guard reference.count >= 4 else { return nil }
        let matches = contents.entries.filter { $0.id.uuidString.lowercased().hasPrefix(reference.lowercased()) }
        return matches.count == 1 ? matches[0] : nil
    }
}

/// What `toolsmith shelf` prints, or its JSON form.
public struct ShelfReport: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var number: Int
        public var id: String
        public var kind: String
        public var title: String
        public var paths: [String]
        public var text: String?
        public var pinned: Bool
        public var added: Date
    }

    public var entries: [Entry]

    public init(_ contents: DropShelfContents, imagePath: (String) -> String) {
        entries = contents.entries.enumerated().map { index, entry in
            Entry(number: index + 1, id: entry.id.uuidString, kind: entry.kind.rawValue, title: entry.title(locale: Locale(identifier: "en")),
                  paths: entry.kind == .image ? entry.imageName.map { [imagePath($0)] } ?? [] : entry.files.map(\.path),
                  text: entry.kind == .text || entry.kind == .link ? entry.text : nil, pinned: entry.pinned, added: entry.addedAt)
        }
    }

    public var text: String {
        guard !entries.isEmpty else { return "The shelf is empty." }
        return entries.map { entry in
            let head = "\(entry.number)  \(entry.title)  [\(entry.kind)\(entry.pinned ? ", pinned" : "")]  \(entry.id.prefix(8).lowercased())"
            return ([head] + entry.paths.map { "    \($0)" }).joined(separator: "\n")
        }
        .joined(separator: "\n")
    }
}
