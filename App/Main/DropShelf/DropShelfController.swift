import AppKit
import Combine
import ToolsmithKit

/// The shelf's entries and what can be done with them, for the edge window, the menu bar panel,
/// the launcher and the command line alike.
@MainActor final class DropShelfController: ObservableObject {
    @Published private(set) var entries: [ShelfEntry] = []
    @Published private(set) var options: DropShelfOptions
    @Published var selectedID: UUID?
    /// Something is being dragged over the shelf.
    @Published var isTargeted = false

    /// The shelf as it was before the last removal by hand, until something else changes it or it is put away.
    @Published private(set) var beforeRemoval: [ShelfEntry]?

    let store: DropShelfStore
    let thumbnails = ShelfThumbnails()
    /// True while an entry is being dragged out of the shelf.
    private(set) var draggingOut = false
    /// The last entry left by being dragged out.
    var onDraggedOut: () -> Void = {}

    init(store: DropShelfStore) {
        self.store = store
        options = store.options
        entries = store.contents.entries
    }

    // MARK: Adding

    /// Takes what a drop (or the clipboard) carries. False when there was nothing the shelf can hold.
    @discardableResult
    func add(from pasteboard: NSPasteboard) -> Bool {
        let now = Date()
        let found = ShelfPasteboard.entries(from: pasteboard, store: store, at: now)
        if !found.isEmpty {
            change { contents in found.reversed().forEach { contents.add($0) } }
            selectedID = entries.first?.id
            return true
        }
        return ShelfPasteboard.receivePromises(from: pasteboard, store: store) { [weak self] files in
            guard let self, !files.isEmpty else { return }
            self.change { $0.add(.files(files, at: Date())) }
            self.selectedID = self.entries.first?.id
        }
    }

    func add(files urls: [URL]) {
        guard !urls.isEmpty else { return }
        change { $0.add(.files(urls.map(ShelfPasteboard.file(for:)), at: Date())) }
    }

    func add(text: String) {
        change { $0.add(.text(text, at: Date())) }
    }

    @discardableResult
    func addClipboard() -> Bool { add(from: .general) }

    // MARK: Changing

    /// `undoable`: from the shelf's own screens, where a way back is shown.
    func remove(_ id: UUID, undoable: Bool = false) {
        change(undoable: undoable) { $0.remove(id) }
        if selectedID == id { selectedID = entries.first?.id }
    }

    func setPinned(_ id: UUID, _ pinned: Bool) { change { $0.setPinned(id, pinned) } }
    func unstack(_ id: UUID) { change { $0.unstack(id) } }
    func clear(keepPinned: Bool, undoable: Bool = false) { change(undoable: undoable) { $0.clear(keepPinned: keepPinned) } }

    /// How many entries the undo brings back.
    var removedCount: Int { max(0, (beforeRemoval?.count ?? 0) - entries.count) }

    func undoRemoval() {
        guard let before = beforeRemoval else { return }
        change { $0.entries = before }
    }

    /// The removal can no longer be undone: the shelf's own files of what was removed go now.
    func endUndo() {
        guard beforeRemoval != nil else { return }
        beforeRemoval = nil
        store.removeUnusedFiles()
    }

    func updateOptions(_ edit: (inout DropShelfOptions) -> Void) {
        store.updateOptions(edit)
        options = store.options
    }

    /// Follows moved files and drops the gone ones (on start and whenever the shelf comes out).
    func refresh() {
        change { $0.refresh(locate: ShelfPasteboard.locate) }
    }

    private func change(undoable: Bool = false, _ edit: (inout DropShelfContents) -> Void) {
        let before = store.contents.entries
        // The files of an earlier removal stay until its undo ends, whatever this change is.
        store.update(keepingFiles: undoable, edit)
        entries = store.contents.entries
        guard entries != before else { return }
        if undoable { beforeRemoval = before } else { endUndo() }
    }

    func entry(_ id: UUID) -> ShelfEntry? { entries.first { $0.id == id } }

    // MARK: Using

    /// The files an entry stands for: its files, or the stored image.
    func urls(of entry: ShelfEntry) -> [URL] {
        switch entry.kind {
        case .files: return entry.files.map { URL(fileURLWithPath: $0.path) }
        case .image: return entry.imageName.map { [store.imageURL($0)] } ?? []
        case .text, .link: return []
        }
    }

    func open(_ id: UUID) {
        guard let entry = entry(id) else { return }
        if entry.kind == .link, let text = entry.text, let url = URL(string: text) {
            NSWorkspace.shared.open(url)
        } else {
            urls(of: entry).forEach { NSWorkspace.shared.open($0) }
        }
    }

    func reveal(_ id: UUID) {
        guard let entry = entry(id) else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls(of: entry))
    }

    func copy(_ id: UUID) {
        guard let entry = entry(id) else { return }
        ShelfPasteboard.copy(entry, store: store)
    }

    // MARK: Dragging out

    func writers(for id: UUID) -> [NSPasteboardWriting] {
        guard let entry = entry(id) else { return [] }
        return ShelfPasteboard.writers(for: entry, store: store)
    }

    func dragOutBegan() { draggingOut = true }

    /// A drag out ended. Taken by another app (any operation): the entry leaves the shelf unless pinned
    /// or the setting keeps it. Its files may have been moved by the drop, so the rest are looked up again.
    func dragOutEnded(_ id: UUID, operation: NSDragOperation) {
        draggingOut = false
        guard !operation.isEmpty else { return }
        if options.removeAfterDragOut, entry(id)?.pinned == false {
            remove(id)
            if entries.isEmpty { onDraggedOut() }
        }
        refresh()
    }
}
