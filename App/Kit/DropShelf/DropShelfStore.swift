import Foundation

/// A file on the shelf: the shelf holds a reference, never a copy. The bookmark follows the file
/// when it is moved or renamed; the path is where it was last seen.
public struct ShelfFile: Codable, Equatable, Hashable, Sendable {
    public var path: String
    public var bookmark: Data?

    public init(path: String, bookmark: Data? = nil) {
        self.path = path
        self.bookmark = bookmark
    }

    public var name: String { (path as NSString).lastPathComponent }
}

/// One thing on the shelf: files dropped together (a stack when there are several), a piece of
/// text, a link, or an image that came without a file (saved in the shelf's own folder).
public struct ShelfEntry: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case files, text, link, image
    }

    public var id: UUID
    public var kind: Kind
    public var files: [ShelfFile]
    public var text: String?
    /// The image's file name in the shelf's folder.
    public var imageName: String?
    public var addedAt: Date
    /// Kept on the shelf after it is dragged out.
    public var pinned: Bool

    public init(id: UUID = UUID(), kind: Kind, files: [ShelfFile] = [], text: String? = nil, imageName: String? = nil,
                addedAt: Date, pinned: Bool = false) {
        self.id = id
        self.kind = kind
        self.files = files
        self.text = text
        self.imageName = imageName
        self.addedAt = addedAt
        self.pinned = pinned
    }

    public static func files(_ files: [ShelfFile], at date: Date) -> ShelfEntry { ShelfEntry(kind: .files, files: files, addedAt: date) }
    public static func text(_ text: String, at date: Date) -> ShelfEntry { ShelfEntry(kind: .text, text: text, addedAt: date) }
    public static func link(_ url: String, at date: Date) -> ShelfEntry { ShelfEntry(kind: .link, text: url, addedAt: date) }
    public static func image(named name: String, at date: Date) -> ShelfEntry { ShelfEntry(kind: .image, imageName: name, addedAt: date) }

    public var isStack: Bool { kind == .files && files.count > 1 }

    /// What the row says first: the file's name, "Report.pdf and 2 more", the text's first line, the link.
    public func title(locale: Locale = .app) -> String {
        switch kind {
        case .files:
            guard let first = files.first else { return "" }
            return files.count > 1 ? localized("\(first.name) and \(files.count - 1) more", locale: locale) : first.name
        case .text:
            let line = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first.map(String.init) ?? ""
            return String(line.prefix(120))
        case .link:
            return text ?? ""
        case .image:
            return localized("Image", locale: locale)
        }
    }
}

/// What the shelf keeps, newest first.
public struct DropShelfContents: Codable, Equatable, Sendable {
    public var entries: [ShelfEntry]

    public init(entries: [ShelfEntry] = []) {
        self.entries = entries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = try container.decodeIfPresent([ShelfEntry].self, forKey: .entries) ?? []
    }

    /// Puts an entry on top. The same files (or the same text, link) already on the shelf move up
    /// instead of appearing twice; a pinned one stays pinned.
    public mutating func add(_ entry: ShelfEntry) {
        var entry = entry
        if let index = entries.firstIndex(where: { $0.sameContent(as: entry) }) {
            entry.pinned = entries[index].pinned
            entry.id = entries[index].id
            entries.remove(at: index)
        }
        entries.insert(entry, at: 0)
    }

    public mutating func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
    }

    /// Takes one file out of a stack; the stack goes when its last file does.
    public mutating func remove(file path: String, from id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].files.removeAll { $0.path == path }
        if entries[index].kind == .files, entries[index].files.isEmpty { entries.remove(at: index) }
    }

    public mutating func setPinned(_ id: UUID, _ pinned: Bool) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].pinned = pinned
    }

    /// Splits a stack into one entry per file, in place.
    public mutating func unstack(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].isStack else { return }
        let stack = entries[index]
        let singles = stack.files.map { ShelfEntry(kind: .files, files: [$0], addedAt: stack.addedAt, pinned: stack.pinned) }
        entries.replaceSubrange(index...index, with: singles)
    }

    /// Removes everything, or everything not pinned.
    public mutating func clear(keepPinned: Bool) {
        entries.removeAll { !keepPinned || !$0.pinned }
    }

    /// Follows moved files and drops the ones that are gone. `locate` answers where a file is now
    /// (nil when it no longer exists). Entries left without files go. Returns whether anything changed.
    @discardableResult
    public mutating func refresh(locate: (ShelfFile) -> ShelfFile?) -> Bool {
        var changed = false
        entries = entries.compactMap { entry in
            guard entry.kind == .files else { return entry }
            var entry = entry
            let found = entry.files.compactMap(locate)
            if found != entry.files {
                changed = true
                entry.files = found
            }
            return entry.files.isEmpty ? nil : entry
        }
        return changed
    }

    /// The names in the shelf's `items/` folder that entries use: images, and the folders received files sit in.
    public func ownedNames(in items: String) -> Set<String> {
        let folder = (items as NSString).standardizingPath + "/"
        let received = entries.flatMap(\.files).map(\.path).filter { $0.hasPrefix(folder) }.compactMap {
            String($0.dropFirst(folder.count)).split(separator: "/").first.map(String.init)
        }
        return Set(entries.compactMap(\.imageName) + received)
    }
}

extension ShelfEntry {
    func sameContent(as other: ShelfEntry) -> Bool {
        guard kind == other.kind else { return false }
        switch kind {
        case .files: return Set(files.map(\.path)) == Set(other.files.map(\.path))
        case .text, .link: return text == other.text
        case .image: return imageName == other.imageName
        }
    }
}

/// When the shelf comes out by itself.
public enum DropShelfTrigger: String, Codable, CaseIterable, Sendable {
    /// As soon as something is dragged.
    case dragStart
    /// When something is dragged to the edge of the screen the shelf sits on.
    case dragToEdge
    /// Only from the menu bar, the launcher or the shortcut.
    case manual
}

public enum DropShelfSide: String, Codable, CaseIterable, Sendable {
    case left, right
}

/// The shelf's settings, kept with its contents.
public struct DropShelfOptions: Codable, Equatable, Sendable {
    public var trigger: DropShelfTrigger
    public var side: DropShelfSide
    /// An entry dragged out of the shelf leaves it (pinned ones stay).
    public var removeAfterDragOut: Bool

    public init(trigger: DropShelfTrigger = .dragStart, side: DropShelfSide = .right, removeAfterDragOut: Bool = true) {
        self.trigger = trigger
        self.side = side
        self.removeAfterDragOut = removeAfterDragOut
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trigger = try container.decodeIfPresent(DropShelfTrigger.self, forKey: .trigger) ?? .dragStart
        side = try container.decodeIfPresent(DropShelfSide.self, forKey: .side) ?? .right
        removeAfterDragOut = try container.decodeIfPresent(Bool.self, forKey: .removeAfterDragOut) ?? true
    }
}

/// The shelf's folder in the support folder: `shelf.json` (entries and options) and `items/`, the
/// files the shelf owns: images that came without a file, and files received from apps that drag
/// a promise (Mail attachments, Photos). Everything else on the shelf is a reference.
public final class DropShelfStore {
    struct File: Codable, Equatable {
        var contents = DropShelfContents()
        var options = DropShelfOptions()

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            contents = try container.decodeIfPresent(DropShelfContents.self, forKey: .contents) ?? DropShelfContents()
            options = try container.decodeIfPresent(DropShelfOptions.self, forKey: .options) ?? DropShelfOptions()
        }
    }

    public let directory: URL
    private var document: JSONDocument<File>
    private var file = File()

    public var contents: DropShelfContents { file.contents }
    public var options: DropShelfOptions { file.options }
    public var itemsDirectory: URL { directory.appendingPathComponent("items", isDirectory: true) }

    public init(directory: URL) {
        self.directory = directory
        document = JSONDocument(fileURL: directory.appendingPathComponent("shelf.json"))
        if let loaded = document.load() { file = loaded }
    }

    /// `keepingFiles` leaves the shelf's own files of removed entries in place, so the removal can be
    /// undone; `removeUnusedFiles()` (or the next plain update) deletes them.
    public func update(keepingFiles: Bool = false, _ change: (inout DropShelfContents) -> Void) {
        var next = file.contents
        change(&next)
        guard next != file.contents else { return }
        file.contents = next
        save()
        if !keepingFiles { removeUnusedFiles() }
    }

    public func updateOptions(_ change: (inout DropShelfOptions) -> Void) {
        var next = file.options
        change(&next)
        guard next != file.options else { return }
        file.options = next
        save()
    }

    /// Saves image data as a file of the shelf's own and returns its name.
    public func saveImage(_ data: Data, extension pathExtension: String) throws -> String {
        try FileManager.default.createDirectory(at: itemsDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = "\(UUID().uuidString).\(pathExtension)"
        try data.write(to: itemsDirectory.appendingPathComponent(name), options: .atomic)
        return name
    }

    /// A folder of its own inside `items/` for files an app hands over by promise (they keep their names).
    public func newReceivingFolder() throws -> URL {
        let folder = itemsDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }

    public func imageURL(_ name: String) -> URL { itemsDirectory.appendingPathComponent(name) }

    private func save() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        document.save(file)
    }

    /// Removes owned files no entry refers to (removed entries, a crash between saving and adding).
    public func removeUnusedFiles() {
        let used = file.contents.ownedNames(in: itemsDirectory.path)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: itemsDirectory.path) else { return }
        for name in names where !used.contains(name) {
            try? FileManager.default.removeItem(at: itemsDirectory.appendingPathComponent(name))
        }
    }
}
