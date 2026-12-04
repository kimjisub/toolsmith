import AppKit
import ToolsmithKit
import UniformTypeIdentifiers

/// Turning what is dropped (or copied) into shelf entries, and entries back into what a drag out carries.
@MainActor enum ShelfPasteboard {
    /// The types the shelf takes, in the order it prefers them.
    static let acceptedTypes: [NSPasteboard.PasteboardType] =
        [.fileURL, .URL, .png, .tiff, .string] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    /// What a pasteboard holds, as entries, synchronously: files (one entry, a stack for several),
    /// a link, an image or text. File promises are left to `receivePromises`.
    static func entries(from pasteboard: NSPasteboard, store: DropShelfStore, at date: Date) -> [ShelfEntry] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return [.files(urls.map(file(for:)), at: date)]
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], let url = urls.first, url.scheme != nil {
            return [.link(url.absoluteString, at: date)]
        }
        if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff).flatMap(png(fromTIFF:)),
           let name = try? store.saveImage(data, extension: "png") {
            return [.image(named: name, at: date)]
        }
        if let text = pasteboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), let scheme = url.scheme, ["http", "https"].contains(scheme) {
                return [.link(url.absoluteString, at: date)]
            }
            return [.text(text, at: date)]
        }
        return []
    }

    /// Files an app hands over by promise (Mail attachments, Photos), received into the shelf's own
    /// folder; `done` gets them as one entry.
    static func receivePromises(from pasteboard: NSPasteboard, store: DropShelfStore, done: @escaping @MainActor ([ShelfFile]) -> Void) -> Bool {
        guard let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver],
              !receivers.isEmpty, let folder = try? store.newReceivingFolder() else { return false }
        // Every callback comes on the main queue, one after another.
        let group = DispatchGroup()
        var received: [URL] = []
        for receiver in receivers {
            group.enter()
            receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { url, error in
                if error == nil { received.append(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { done(received.sorted { $0.path < $1.path }.map(file(for:))) }
        }
        return true
    }

    static func file(for url: URL) -> ShelfFile {
        ShelfFile(path: url.standardizedFileURL.path, bookmark: try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
    }

    /// Where a file is now: its bookmark follows a move or rename. nil when it is gone.
    nonisolated static func locate(_ file: ShelfFile) -> ShelfFile? {
        if let bookmark = file.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale),
               FileManager.default.fileExists(atPath: url.path) {
                let path = url.standardizedFileURL.path
                guard path != file.path || stale else { return file }
                return ShelfFile(path: path, bookmark: (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)) ?? bookmark)
            }
        }
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// One writer per thing a drag out carries: each file of a stack, the stored image as a file, the text, the link.
    static func writers(for entry: ShelfEntry, store: DropShelfStore) -> [NSPasteboardWriting] {
        switch entry.kind {
        case .files:
            return entry.files.map { URL(fileURLWithPath: $0.path) as NSURL }
        case .image:
            return entry.imageName.map { [store.imageURL($0) as NSURL] } ?? []
        case .text:
            return [(entry.text ?? "") as NSString]
        case .link:
            let item = NSPasteboardItem()
            if let text = entry.text {
                item.setString(text, forType: .URL)
                item.setString(text, forType: .string)
            }
            return [item]
        }
    }

    /// Puts an entry on the clipboard, as a drag out would carry it.
    static func copy(_ entry: ShelfEntry, store: DropShelfStore) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(writers(for: entry, store: store))
    }

    private static func png(fromTIFF data: Data) -> Data? {
        NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
    }
}
