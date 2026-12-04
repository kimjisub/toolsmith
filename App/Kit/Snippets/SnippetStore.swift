import Foundation

/// The snippets of this Mac, kept in one JSON file. They never leave the Mac.
///
/// The file holds the snippets sealed with a `ClipCipher` (the app keeps its key in the keychain), so
/// another program of the same user reading the file gets nothing it can use, and cannot change or
/// slip in a snippet the user would later paste.
public final class SnippetStore {
    private struct File: Codable {
        /// 2: the snippets are sealed (`sealed`). 1 kept them in the open (`snippets`); such a file is
        /// read once and sealed in place.
        var schemaVersion = 2
        var snippets: [Snippet]?
        var sealed: Data?
    }

    /// The field the sealed list is bound to.
    private static let field = "snippets"

    private var document: JSONDocument<File>
    private let cipher: ClipCipher?
    private let now: () -> Date
    /// In the order they were made.
    public private(set) var snippets: [Snippet] = []
    /// True when a file was there and could not be read, or was sealed under another key or altered.
    /// That file was moved aside (`snippets.broken.json`) rather than overwritten, so it can be put back.
    public var loadFailed: Bool { document.loadFailed }
    /// True when there is no key (the keychain could not be read): the file is left alone, nothing is
    /// shown and nothing can be saved.
    public var isLocked: Bool { cipher == nil }
    /// False when a file that could not be read is still in place, or there is no key: writing would
    /// replace the file.
    private var canWrite: Bool { cipher != nil && document.canWrite }

    public init(fileURL: URL, cipher: ClipCipher?, now: @escaping () -> Date = Date.init) {
        document = JSONDocument(fileURL: fileURL)
        self.cipher = cipher
        self.now = now
        guard let cipher, let file = document.load(now: now()) else { return }
        let loaded: [Snippet]
        if let sealed = file.sealed {
            guard let opened = try? cipher.open(sealed, field: Self.field), let list = try? Self.decoder.decode([Snippet].self, from: opened) else {
                document.setAside(now: now())
                return
            }
            loaded = list
        } else {
            loaded = file.snippets ?? []
        }
        // A hand-edited file may repeat an id or hold an entry with nothing in it.
        var seen: Set<UUID> = []
        snippets = loaded.filter { Snippet.isValid(name: $0.name, body: $0.body) && seen.insert($0.id).inserted }
        if file.sealed == nil, file.snippets != nil { save() }
    }

    public func snippet(_ id: UUID) -> Snippet? { snippets.first { $0.id == id } }

    /// nil, and nothing changes, when the name or the body is empty.
    @discardableResult public func add(name: String, body: String) -> Snippet? {
        guard canWrite, Snippet.isValid(name: name, body: body) else { return nil }
        let moment = now()
        let snippet = Snippet(id: UUID(), name: name, body: body, createdAt: moment, updatedAt: moment)
        snippets.append(snippet)
        save()
        return snippet
    }

    /// False, and nothing changes, when there is no such snippet or the new name or body is empty.
    @discardableResult public func update(_ id: UUID, name: String, body: String) -> Bool {
        guard canWrite, Snippet.isValid(name: name, body: body), let index = snippets.firstIndex(where: { $0.id == id }) else { return false }
        guard snippets[index].name != name || snippets[index].body != body else { return true }
        snippets[index].name = name
        snippets[index].body = body
        snippets[index].updatedAt = now()
        save()
        return true
    }

    public func remove(_ id: UUID) {
        guard canWrite, snippets.contains(where: { $0.id == id }) else { return }
        snippets.removeAll { $0.id == id }
        save()
    }

    private func save() {
        guard let cipher, let data = try? Self.encoder.encode(snippets), let sealed = try? cipher.seal(data, field: Self.field) else { return }
        document.save(File(sealed: sealed))
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
