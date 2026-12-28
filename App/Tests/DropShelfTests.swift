import XCTest
@testable import ToolsmithKit

final class DropShelfTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)
    private func file(_ path: String) -> ShelfFile { ShelfFile(path: path) }

    func testNewestFirstAndTheSameContentMovesUpInsteadOfRepeating() {
        var shelf = DropShelfContents()
        shelf.add(.files([file("/a/Report.pdf")], at: day))
        shelf.add(.text("hello", at: day))
        shelf.setPinned(shelf.entries[1].id, true)
        let reportID = shelf.entries[1].id
        shelf.add(.files([file("/a/Report.pdf")], at: day.addingTimeInterval(60)))
        XCTAssertEqual(shelf.entries.count, 2)
        XCTAssertEqual(shelf.entries[0].id, reportID, "the same entry, moved up")
        XCTAssertTrue(shelf.entries[0].pinned, "and still pinned")
        XCTAssertEqual(shelf.entries[0].addedAt, day.addingTimeInterval(60))
        shelf.add(.text("hello", at: day))
        XCTAssertEqual(shelf.entries.map(\.kind), [.text, .files])
    }

    func testStacks() {
        var shelf = DropShelfContents()
        shelf.add(.files([file("/a/1.png"), file("/a/2.png"), file("/a/3.png")], at: day))
        let id = shelf.entries[0].id
        XCTAssertTrue(shelf.entries[0].isStack)
        XCTAssertEqual(shelf.entries[0].title(locale: Locale(identifier: "en")), "1.png and 2 more")
        shelf.remove(file: "/a/2.png", from: id)
        XCTAssertEqual(shelf.entries[0].files.map(\.name), ["1.png", "3.png"])
        shelf.unstack(id)
        XCTAssertEqual(shelf.entries.map { $0.files.map(\.name) }, [["1.png"], ["3.png"]])
        shelf.remove(file: "/a/1.png", from: shelf.entries[0].id)
        XCTAssertEqual(shelf.entries.count, 1, "an entry goes with its last file")
        // The same set of files, in another order, is the same stack.
        shelf.add(.files([file("/b"), file("/c")], at: day))
        shelf.add(.files([file("/c"), file("/b")], at: day))
        XCTAssertEqual(shelf.entries.count, 2)
    }

    func testTitles() {
        let english = Locale(identifier: "en")
        XCTAssertEqual(ShelfEntry.text("\n  first line\nsecond", at: day).title(locale: english), "first line")
        XCTAssertEqual(ShelfEntry.link("https://example.com", at: day).title(locale: english), "https://example.com")
        XCTAssertEqual(ShelfEntry.image(named: "x.png", at: day).title(locale: english), "Image")
        XCTAssertEqual(ShelfEntry.files([file("/a/Notes.txt")], at: day).title(locale: english), "Notes.txt")
    }

    func testClearKeepsPinnedUnlessAll() {
        var shelf = DropShelfContents()
        shelf.add(.text("a", at: day))
        shelf.add(.text("b", at: day))
        shelf.setPinned(shelf.entries[0].id, true)
        shelf.clear(keepPinned: true)
        XCTAssertEqual(shelf.entries.map(\.text), ["b"])
        shelf.clear(keepPinned: false)
        XCTAssertTrue(shelf.entries.isEmpty)
    }

    func testRefreshFollowsMovedFilesAndDropsGoneOnes() {
        var shelf = DropShelfContents()
        shelf.add(.files([file("/a/gone.txt")], at: day))
        shelf.add(.files([file("/a/moved.txt"), file("/a/gone2.txt")], at: day))
        shelf.add(.text("stays", at: day))
        let changed = shelf.refresh { file in
            switch file.path {
            case "/a/moved.txt": return ShelfFile(path: "/b/moved.txt")
            default: return nil
            }
        }
        XCTAssertTrue(changed)
        XCTAssertEqual(shelf.entries.count, 2)
        XCTAssertEqual(shelf.entries[1].files.map(\.path), ["/b/moved.txt"])
        XCTAssertFalse(shelf.refresh { $0 }, "nothing moved")
    }

    func testStoreRoundTripsAndRemovesUnusedImages() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DropShelfStore(directory: folder)
        let kept = try store.saveImage(Data([1, 2, 3]), extension: "png")
        let dropped = try store.saveImage(Data([4]), extension: "png")
        store.update { $0.add(.image(named: kept, at: day)) }
        store.updateOptions { $0.side = .left; $0.trigger = .dragToEdge }
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.imageURL(kept).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.imageURL(dropped).path), "no entry used it")
        let reopened = DropShelfStore(directory: folder)
        XCTAssertEqual(reopened.contents, store.contents)
        XCTAssertEqual(reopened.options, DropShelfOptions(trigger: .dragToEdge, side: .left, removeAfterDragOut: true))
        let received = try reopened.newReceivingFolder().appendingPathComponent("Attachment.pdf")
        try Data([9]).write(to: received)
        reopened.update { $0.add(.files([ShelfFile(path: received.path)], at: day)) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: received.path), "a received file is kept while on the shelf")
        reopened.update { $0.clear(keepPinned: false) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.imageURL(kept).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: received.path))
        let empty = try JSONDecoder().decode(DropShelfOptions.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, DropShelfOptions())
    }

    func testCommandLine() throws {
        XCTAssertEqual(try ShelfCommand.parse([]), .list)
        XCTAssertEqual(try ShelfCommand.parse(["add", "a.txt", "b dir"]), .add(["a.txt", "b dir"]))
        XCTAssertEqual(try ShelfCommand.parse(["text", "hello", "world"]), .addText("hello world"))
        XCTAssertEqual(try ShelfCommand.parse(["remove", "2"]), .remove("2"))
        XCTAssertEqual(try ShelfCommand.parse(["clear", "--all"]), .clear(all: true))
        XCTAssertEqual(try ShelfCommand.parse(["show"]), .show)
        for words in [["add"], ["text", " "], ["remove"], ["clear", "now"], ["list", "x"], ["toss"]] {
            XCTAssertThrowsError(try ShelfCommand.parse(words), "\(words)")
        }
        XCTAssertEqual(CLIHelp.answer(CLIRequest(arguments: ["shelf", "--help"]))?.output, ShelfCommand.usage)
        let request = CLIRequest(arguments: [], workingDirectory: "/Users/me/Desktop")
        XCTAssertEqual(request.absolutePath("a.pdf"), "/Users/me/Desktop/a.pdf")
        XCTAssertEqual(request.absolutePath("../b/./c.txt"), "/Users/me/b/c.txt")
        XCTAssertEqual(request.absolutePath("/tmp/x"), "/tmp/x")
        XCTAssertEqual(request.absolutePath("~/y").hasPrefix(NSHomeDirectory()), true)
        let old = try JSONDecoder().decode(CLIRequest.self, from: Data(#"{"arguments":["shelf"]}"#.utf8))
        XCTAssertNil(old.workingDirectory, "a request from an older tool")

        var shelf = DropShelfContents()
        shelf.add(.text("older", at: day))
        shelf.add(.files([file("/a/x.pdf"), file("/a/y.pdf")], at: day))
        XCTAssertEqual(ShelfCommand.entry("2", in: shelf)?.text, "older")
        XCTAssertNil(ShelfCommand.entry("3", in: shelf))
        XCTAssertEqual(ShelfCommand.entry(String(shelf.entries[0].id.uuidString.prefix(6)), in: shelf)?.id, shelf.entries[0].id)
        var numeric = DropShelfContents()
        numeric.add(ShelfEntry(id: UUID(uuidString: "57522245-9BC7-4DDB-9A63-362ABA6CBBD9")!, kind: .text, text: "digits", addedAt: day))
        XCTAssertEqual(ShelfCommand.entry("575222", in: numeric)?.text, "digits", "an id that starts with digits")
        XCTAssertNil(ShelfCommand.entry("5", in: numeric), "a number past the end, not an id")
        XCTAssertEqual(ShelfReport(shelf, imagePath: { $0 }).text, """
        1  x.pdf and 1 more  [files]  \(shelf.entries[0].id.uuidString.prefix(8).lowercased())
            /a/x.pdf
            /a/y.pdf
        2  older  [text]  \(shelf.entries[1].id.uuidString.prefix(8).lowercased())
        """)
        XCTAssertEqual(ShelfReport(DropShelfContents(), imagePath: { $0 }).text, "The shelf is empty.")
    }

    func testARemovalThatCanBeUndoneKeepsTheShelfsOwnFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DropShelfStore(directory: folder)
        let name = try store.saveImage(Data([1, 2, 3]), extension: "png")
        store.update { $0.add(.image(named: name, at: self.day)) }
        let before = store.contents
        store.update(keepingFiles: true) { $0.clear(keepPinned: false) }
        XCTAssertTrue(store.contents.entries.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.imageURL(name).path))
        store.update { $0 = before }
        XCTAssertEqual(store.contents, before)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.imageURL(name).path), "back, with its picture")
        store.update(keepingFiles: true) { $0.clear(keepPinned: false) }
        store.removeUnusedFiles()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.imageURL(name).path))
    }
}
