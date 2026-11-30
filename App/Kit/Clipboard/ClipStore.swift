import Foundation
import SQLite3

/// The clipboard history on disk: a SQLite file plus one file per stored image or formatted text.
/// What was copied (text, file paths, the app it came from, images) is sealed with `ClipCipher`;
/// only the kind, size, times and pins are plain. Lives in one folder on this Mac and is sent
/// nowhere. Use from one thread (the main thread).
public final class ClipStore {
    public enum StoreError: Error { case open(String), empty, write(String) }

    /// Only the start of a long text is searchable; enough to find it, bounded for speed.
    static let searchableCharacters = 4_000
    /// `PRAGMA user_version`: 0 kept everything as plain text, 1 seals it.
    static let sealedVersion: Int32 = 1
    /// Sealed into `meta` to tell whether the history was written with the key in hand.
    private static let checkValue = Data("toolsmith clipboard history".utf8)

    private var db: OpaquePointer?
    private let blobs: URL
    private let cipher: ClipCipher
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(directory: URL, cipher: ClipCipher) throws {
        self.cipher = cipher
        blobs = directory.appendingPathComponent("blobs", isDirectory: true)
        try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("clipboard.sqlite").path
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw StoreError.open(String(cString: sqlite3_errmsg(db)))
        }
        try execute("PRAGMA journal_mode = WAL")
        // Deleted entries are overwritten on disk, not just unlinked from the file's index.
        try execute("PRAGMA secure_delete = ON")
        // The text-like columns hold sealed bytes since version 1; SQLite keeps them as written.
        try execute("""
            CREATE TABLE IF NOT EXISTS items(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL, text TEXT, search TEXT NOT NULL, files TEXT, blob TEXT,
                bytes INTEGER NOT NULL, width INTEGER, height INTEGER,
                source_id TEXT, source_name TEXT,
                copied_at REAL NOT NULL, pinned INTEGER NOT NULL DEFAULT 0, hash TEXT NOT NULL UNIQUE)
            """)
        try execute("CREATE INDEX IF NOT EXISTS items_copied_at ON items(copied_at DESC)")
        try execute("CREATE TABLE IF NOT EXISTS meta(name TEXT PRIMARY KEY, value BLOB NOT NULL)")
        try registerSearch()
        try sealPlainHistory()
        try startOverIfKeyChanged()
    }

    deinit { sqlite3_close(db) }

    // MARK: Writing

    /// Stores a copy. Copying the same content again moves the existing entry to the front.
    @discardableResult public func record(_ draft: ClipDraft, at date: Date) throws -> ClipItem {
        let content: Data
        switch draft.kind {
        case .text, .link:
            guard let text = draft.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw StoreError.empty }
            content = Data(text.utf8)
        case .image:
            guard let data = draft.data, !data.isEmpty else { throw StoreError.empty }
            content = data
        case .file:
            guard !draft.fileURLs.isEmpty else { throw StoreError.empty }
            content = Data(draft.fileURLs.joined(separator: "\n").utf8)
        }
        let hash = name(kind: draft.kind, content: content)

        if let existing = first("SELECT * FROM items WHERE hash = ?", [hash]) {
            run("UPDATE items SET copied_at = ?, source_id = ?, source_name = ? WHERE id = ?",
                [date.timeIntervalSince1970, try seal(draft.sourceBundleID, "source_id", of: hash), try seal(draft.sourceName, "source_name", of: hash), existing.id])
            return first("SELECT * FROM items WHERE id = ?", [existing.id]) ?? existing
        }

        // The image itself, or the formatted form (RTF) of a text, is kept as a file beside the database.
        var blobName: String?
        if let blob = draft.kind == .image ? content : draft.data, !blob.isEmpty {
            blobName = "\(hash).bin"
            try writeBlob(blob, named: blobName!)
        }
        let files = draft.fileURLs.isEmpty ? nil : draft.fileURLs.joined(separator: "\n")
        run("""
            INSERT INTO items(kind, text, search, files, blob, bytes, width, height, source_id, source_name, copied_at, pinned, hash)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
            """,
            [draft.kind.rawValue, try seal(draft.text, "text", of: hash),
             try seal(Self.searchText(text: draft.text, files: draft.fileURLs, source: draft.sourceName), "search", of: hash),
             try seal(files, "files", of: hash), blobName, content.count, draft.width, draft.height,
             try seal(draft.sourceBundleID, "source_id", of: hash), try seal(draft.sourceName, "source_name", of: hash), date.timeIntervalSince1970, hash])
        guard let item = first("SELECT * FROM items WHERE hash = ?", [hash]) else { throw StoreError.write(lastError) }
        return item
    }

    public func setPinned(_ id: Int64, _ pinned: Bool) {
        run("UPDATE items SET pinned = ? WHERE id = ?", [pinned ? 1 : 0, id])
    }

    /// Moves an entry to the front (it was just pasted).
    public func touch(_ id: Int64, at date: Date) {
        run("UPDATE items SET copied_at = ? WHERE id = ?", [date.timeIntervalSince1970, id])
    }

    /// Removes an entry and returns it, so the removal can be undone with `restore`.
    /// A stored image stays on disk until `sweepBlobs`.
    @discardableResult public func delete(_ id: Int64) -> ClipItem? {
        guard let item = first("SELECT * FROM items WHERE id = ?", [id]) else { return nil }
        run("DELETE FROM items WHERE id = ?", [id])
        return item
    }

    /// Puts back an entry removed by `delete`, with its id, time and pin.
    public func restore(_ item: ClipItem) {
        let files = item.fileURLs.isEmpty ? nil : item.fileURLs.joined(separator: "\n")
        let text, search, sealedFiles, sourceID, sourceName: Data?
        do {
            text = try seal(item.text, "text", of: item.hash)
            search = try seal(Self.searchText(text: item.text, files: item.fileURLs, source: item.sourceName), "search", of: item.hash)
            sealedFiles = try seal(files, "files", of: item.hash)
            sourceID = try seal(item.sourceBundleID, "source_id", of: item.hash)
            sourceName = try seal(item.sourceName, "source_name", of: item.hash)
        } catch {
            return
        }
        run("""
            INSERT OR IGNORE INTO items(id, kind, text, search, files, blob, bytes, width, height, source_id, source_name, copied_at, pinned, hash)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [item.id, item.kind.rawValue, text, search, sealedFiles, item.blobName,
             item.bytes, item.width, item.height, sourceID, sourceName, item.copiedAt.timeIntervalSince1970, item.pinned ? 1 : 0, item.hash])
    }

    /// Removes unpinned entries copied before `date`. Returns how many.
    @discardableResult public func purge(olderThan date: Date) -> Int {
        run("DELETE FROM items WHERE pinned = 0 AND copied_at < ?", [date.timeIntervalSince1970])
        let removed = Int(sqlite3_changes(db))
        if removed > 0 { sweepBlobs() }
        return removed
    }

    public func clearAll(keepPinned: Bool) {
        run(keepPinned ? "DELETE FROM items WHERE pinned = 0" : "DELETE FROM items", [])
        // The write-ahead log still holds the old pages; fold it into the (now overwritten) file and empty it.
        run("PRAGMA wal_checkpoint(TRUNCATE)", [])
    }

    /// Deletes stored images no entry refers to any more. Returns how many files were removed.
    @discardableResult public func sweepBlobs() -> Int {
        // If the list of files in use cannot be read, delete nothing: an empty answer here would
        // mean "no file is in use" and take every stored image with it.
        guard let check = prepare("SELECT blob FROM items WHERE blob IS NOT NULL", []) else { return 0 }
        var used: Set<String> = []
        while sqlite3_step(check) == SQLITE_ROW {
            if let text = sqlite3_column_text(check, 0) { used.insert(String(cString: text)) }
        }
        sqlite3_finalize(check)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: blobs.path)) ?? []
        var removed = 0
        for file in files where !used.contains(file) {
            if (try? FileManager.default.removeItem(at: blobs.appendingPathComponent(file))) != nil { removed += 1 }
        }
        return removed
    }

    // MARK: Reading

    /// Entries newest first. `query` is matched against the text, file names and source app,
    /// by typed letters, so a Hangul syllable still being composed matches.
    public func items(query: String, kind: ClipKind?, pinnedOnly: Bool, limit: Int, offset: Int) -> [ClipItem] {
        var conditions: [String] = []
        var values: [Any?] = []
        let needle = HangulText.jamo(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if !needle.isEmpty {
            // instr, not LIKE: the query is plain text, % and _ mean themselves. The search text is
            // opened row by row inside SQLite (`clip_search`) and never written out in the open.
            conditions.append("instr(clip_search(search, hash), ?) > 0")
            values.append(needle)
        }
        if let kind {
            conditions.append("kind = ?")
            values.append(kind.rawValue)
        }
        if pinnedOnly { conditions.append("pinned = 1") }
        let filter = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        return all("SELECT * FROM items \(filter) ORDER BY copied_at DESC, id DESC LIMIT ? OFFSET ?", values + [limit, offset])
    }

    public func item(id: Int64) -> ClipItem? { first("SELECT * FROM items WHERE id = ?", [id]) }

    public func stats() -> (count: Int, bytes: Int) {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*), COALESCE(SUM(bytes), 0) FROM items", -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else { return (0, 0) }
        return (Int(sqlite3_column_int64(statement, 0)), Int(sqlite3_column_int64(statement, 1)))
    }

    /// The stored image, or the formatted form of a text, opened. nil when it is gone or damaged.
    public func blob(for item: ClipItem) -> Data? {
        guard let name = item.blobName, let sealed = try? Data(contentsOf: blobs.appendingPathComponent(name)) else { return nil }
        return try? cipher.open(sealed, field: Self.field("blob", of: name))
    }

    func blobURL(for item: ClipItem) -> URL? {
        item.blobName.map { blobs.appendingPathComponent($0) }
    }

    // MARK: Sealing

    static func searchText(text: String?, files: [String], source: String?) -> String {
        var parts: [String] = []
        if let text { parts.append(String(text.prefix(searchableCharacters))) }
        parts.append(contentsOf: files.map { ($0 as NSString).lastPathComponent })
        if let source { parts.append(source) }
        return HangulText.jamo(parts.joined(separator: "\n"))
    }

    /// The entry's identity: the same kind and content always get the same name.
    private func name(kind: ClipKind, content: Data) -> String {
        cipher.name(Data(kind.rawValue.utf8) + [0] + content)
    }

    /// What a value is sealed to: its column and its entry, so a value moved to another column or
    /// another entry does not open.
    private static func field(_ column: String, of hash: String) -> String { "\(column):\(hash)" }

    private func seal(_ text: String?, _ column: String, of hash: String) throws -> Data? {
        try text.map { try cipher.seal(Data($0.utf8), field: Self.field(column, of: hash)) }
    }

    /// Stored files are named after their entry (`<hash>.bin`).
    private func writeBlob(_ data: Data, named name: String) throws {
        do {
            try cipher.seal(data, field: Self.field("blob", of: name)).write(to: blobs.appendingPathComponent(name), options: .atomic)
        } catch {
            throw StoreError.write(error.localizedDescription)
        }
    }

    /// `clip_search(search, hash)`: the sealed search text opened, for `instr` to look in.
    private func registerSearch() throws {
        final class Box { let cipher: ClipCipher; init(_ cipher: ClipCipher) { self.cipher = cipher } }
        let box = Unmanaged.passRetained(Box(cipher)).toOpaque()
        let status = sqlite3_create_function_v2(db, "clip_search", 2, SQLITE_UTF8 | SQLITE_DETERMINISTIC, box, { context, _, values in
            guard let context, let value = values?[0], let bytes = sqlite3_value_blob(value),
                  let hash = values?[1].flatMap(sqlite3_value_text).map({ String(cString: $0) }),
                  let pointer = sqlite3_user_data(context) else { sqlite3_result_null(context); return }
            let cipher = Unmanaged<Box>.fromOpaque(pointer).takeUnretainedValue().cipher
            let sealed = Data(bytes: bytes, count: Int(sqlite3_value_bytes(value)))
            guard let opened = try? cipher.open(sealed, field: ClipStore.field("search", of: hash)) else {
                sqlite3_result_null(context)
                return
            }
            opened.withUnsafeBytes { buffer in
                sqlite3_result_text(context, buffer.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(buffer.count), ClipStore.transient)
            }
        }, nil, nil, { pointer in
            if let pointer { Unmanaged<Box>.fromOpaque(pointer).release() }
        })
        guard status == SQLITE_OK else { throw StoreError.open(lastError) }
    }

    /// A history from before version 1 kept everything in the open: seal it in place, then rebuild
    /// the file so the plain text is gone from freed pages and the write-ahead log too.
    private func sealPlainHistory() throws {
        guard version < Self.sealedVersion else { return }
        struct Plain { let id: Int64; let kind: ClipKind; let text: String?; let files: String?; let blob: String?; let sourceID: String?; let sourceName: String? }
        var rows: [Plain] = []
        if let statement = prepare("SELECT id, kind, text, files, blob, source_id, source_name FROM items", []) {
            func text(_ index: Int32) -> String? { sqlite3_column_text(statement, index).map { String(cString: $0) } }
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let kind = text(1).flatMap(ClipKind.init(rawValue:)) else { continue }
                rows.append(Plain(id: sqlite3_column_int64(statement, 0), kind: kind, text: text(2), files: text(3), blob: text(4),
                                  sourceID: text(5), sourceName: text(6)))
            }
            sqlite3_finalize(statement)
        }
        var replaced: [URL] = []
        try execute("BEGIN IMMEDIATE")
        do {
            for row in rows {
                let oldBlob = row.blob.map { blobs.appendingPathComponent($0) }
                let blobData = oldBlob.flatMap { try? Data(contentsOf: $0) }
                let content: Data?
                switch row.kind {
                case .text, .link: content = row.text.map { Data($0.utf8) }
                case .image: content = blobData
                case .file: content = row.files.map { Data($0.utf8) }
                }
                guard let content else {
                    run("DELETE FROM items WHERE id = ?", [row.id])
                    continue
                }
                let hash = name(kind: row.kind, content: content)
                var blobName: String?
                if let blobData {
                    blobName = "\(hash).bin"
                    try writeBlob(blobData, named: blobName!)
                }
                if let oldBlob { replaced.append(oldBlob) }
                let files = row.files?.components(separatedBy: "\n") ?? []
                run("UPDATE items SET text = ?, search = ?, files = ?, blob = ?, source_id = ?, source_name = ?, hash = ? WHERE id = ?",
                    [try seal(row.text, "text", of: hash), try seal(Self.searchText(text: row.text, files: files, source: row.sourceName), "search", of: hash),
                     try seal(row.files, "files", of: hash), blobName, try seal(row.sourceID, "source_id", of: hash), try seal(row.sourceName, "source_name", of: hash),
                     hash, row.id])
            }
            try execute("PRAGMA user_version = \(Self.sealedVersion)")
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
        for file in replaced { try? FileManager.default.removeItem(at: file) }
        try execute("VACUUM")
        run("PRAGMA wal_checkpoint(TRUNCATE)", [])
    }

    /// A history sealed with another key (the keychain item was removed or replaced) can never be
    /// read again: start it over instead of keeping entries that cannot be shown.
    private func startOverIfKeyChanged() throws {
        if let stored = meta("check") {
            if (try? cipher.open(stored, field: "check")) == Self.checkValue { return }
            run("DELETE FROM items", [])
            sweepBlobs()
            run("PRAGMA wal_checkpoint(TRUNCATE)", [])
        }
        run("INSERT OR REPLACE INTO meta(name, value) VALUES('check', ?)", [try cipher.seal(Self.checkValue, field: "check")])
    }

    // MARK: SQLite

    private var lastError: String { String(cString: sqlite3_errmsg(db)) }

    private var version: Int32 {
        guard let statement = prepare("PRAGMA user_version", []) else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? sqlite3_column_int(statement, 0) : 0
    }

    private func meta(_ name: String) -> Data? {
        guard let statement = prepare("SELECT value FROM meta WHERE name = ?", [name]) else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return Self.data(statement, 0)
    }

    private static func data(_ statement: OpaquePointer?, _ index: Int32) -> Data? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL, let bytes = sqlite3_column_blob(statement, index) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, index)))
    }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw StoreError.open(lastError) }
    }

    private func prepare(_ sql: String, _ values: [Any?]) -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case nil: sqlite3_bind_null(statement, position)
            case let value as String: sqlite3_bind_text(statement, position, value, -1, Self.transient)
            case let value as Data:
                _ = value.withUnsafeBytes { sqlite3_bind_blob(statement, position, $0.baseAddress, Int32($0.count), Self.transient) }
            case let value as Int: sqlite3_bind_int64(statement, position, Int64(value))
            case let value as Int64: sqlite3_bind_int64(statement, position, value)
            case let value as Double: sqlite3_bind_double(statement, position, value)
            default: sqlite3_bind_null(statement, position)
            }
        }
        return statement
    }

    private func run(_ sql: String, _ values: [Any?]) {
        let statement = prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        sqlite3_step(statement)
    }

    private func first(_ sql: String, _ values: [Any?]) -> ClipItem? { all(sql, values).first }

    private func all(_ sql: String, _ values: [Any?]) -> [ClipItem] {
        guard let statement = prepare(sql, values) else { return [] }
        defer { sqlite3_finalize(statement) }
        var columns: [String: Int32] = [:]
        for index in 0..<sqlite3_column_count(statement) { columns[String(cString: sqlite3_column_name(statement, index))] = index }
        func string(_ name: String) -> String? {
            guard let index = columns[name], sqlite3_column_type(statement, index) != SQLITE_NULL, let text = sqlite3_column_text(statement, index) else { return nil }
            return String(cString: text)
        }
        func int(_ name: String) -> Int? {
            guard let index = columns[name], sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
            return Int(sqlite3_column_int64(statement, index))
        }
        /// nil for an empty column; throws for one that does not open (damaged, or changed by someone else).
        func sealed(_ name: String, of hash: String) throws -> String? {
            guard let index = columns[name], let data = Self.data(statement, index) else { return nil }
            return String(decoding: try cipher.open(data, field: Self.field(name, of: hash)), as: UTF8.self)
        }
        var items: [ClipItem] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = int("id"), let kind = string("kind").flatMap(ClipKind.init(rawValue:)), let hash = string("hash"),
                  let copiedIndex = columns["copied_at"] else { continue }
            let text, files, sourceID, sourceName: String?
            do {
                text = try sealed("text", of: hash)
                files = try sealed("files", of: hash)
                sourceID = try sealed("source_id", of: hash)
                sourceName = try sealed("source_name", of: hash)
            } catch {
                continue
            }
            items.append(ClipItem(
                id: Int64(id), kind: kind, text: text,
                fileURLs: files?.components(separatedBy: "\n") ?? [],
                blobName: string("blob"), bytes: int("bytes") ?? 0, width: int("width"), height: int("height"),
                sourceBundleID: sourceID, sourceName: sourceName,
                copiedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, copiedIndex)),
                pinned: (int("pinned") ?? 0) != 0, hash: hash))
        }
        return items
    }
}
