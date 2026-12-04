import AppKit
import QuickLookThumbnailing

/// Pictures of the files on the shelf: Quick Look's thumbnail (a page, a photo), or the file's icon
/// until it arrives and when there is none. Kept by path while the module runs.
@MainActor final class ShelfThumbnails: ObservableObject {
    @Published private var images: [String: NSImage] = [:]
    private var asked: Set<String> = []
    static let side: CGFloat = 40

    func image(for path: String) -> NSImage {
        if let image = images[path] { return image }
        request(path)
        return NSWorkspace.shared.icon(forFile: path)
    }

    func clear() {
        images = [:]
        asked = []
    }

    private func request(_ path: String) {
        guard !asked.contains(path) else { return }
        asked.insert(path)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: Self.side, height: Self.side),
                                                   scale: scale, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let image = representation?.nsImage else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.images[path] = image } }
        }
    }
}
