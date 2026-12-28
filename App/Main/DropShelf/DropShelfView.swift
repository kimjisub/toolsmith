import AppKit
import SwiftUI
import ToolsmithKit

enum DropShelfStyle {
    static let rowHeight: CGFloat = 52
    static let thumbnail: CGFloat = 40
    static let listMaxHeight: CGFloat = 420
}

/// The shelf window: a head with the count and the way to put it away, the entries, and a light
/// while something is dragged over it.
struct DropShelfWindowView: View {
    @ObservedObject var controller: DropShelfController
    let close: () -> Void
    let quickLook: (UUID) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.s) {
                Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(Brand.accent)
                Text("Drop Shelf").font(.role(.body, weight: .semibold))
                if !controller.entries.isEmpty {
                    Text(verbatim: "\(controller.entries.count)").font(.role(.detail).monospacedDigit()).foregroundStyle(Ink.tertiary)
                }
                Spacer(minLength: Space.s)
                if controller.entries.contains(where: { !$0.pinned }) {
                    IconButton(symbol: "trash", label: String(localized: "Clear Shelf")) { controller.clear(keepPinned: true, undoable: true) }
                }
                IconButton(symbol: "xmark", label: String(localized: "Put Away")) { close() }
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            Line.subtle.frame(height: 1)
            if controller.entries.isEmpty {
                EmptyState(symbol: "tray.and.arrow.down", title: String(localized: "Drop Files Here"),
                           detail: String(localized: "Files, folders, text, links and images wait here until you drag them where they go."))
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    DropShelfList(controller: controller, quickLook: quickLook).padding(Space.s)
                }
                .scrollIndicators(.never)
            }
            if controller.removedCount > 0 {
                Line.subtle.frame(height: 1)
                DropShelfUndoRow(controller: controller).padding(.horizontal, Space.m).padding(.vertical, Space.s)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Ink.primary)
        .glassSurface(corner: Radius.xl)
        .overlay(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
            .strokeBorder(controller.isTargeted ? Brand.accent : Color.clear, lineWidth: 2))
        .animation(.easeOut(duration: 0.12), value: controller.isTargeted)
    }
}

/// The way back after entries were taken off, until the shelf is put away.
struct DropShelfUndoRow: View {
    @ObservedObject var controller: DropShelfController

    var body: some View {
        HStack(spacing: Space.s) {
            Text("\(controller.removedCount) taken off").font(.role(.detail)).foregroundStyle(Ink.tertiary)
            Spacer(minLength: Space.s)
            RowButton(String(localized: "Undo")) { controller.undoRemoval() }
        }
    }
}

/// The entries, newest first. Each row can be dragged out (a stack carries all its files), double-
/// clicked to open, and right-clicked for the rest.
struct DropShelfList: View {
    @ObservedObject var controller: DropShelfController
    let quickLook: (UUID) -> Void

    var body: some View {
        VStack(spacing: Space.xs) {
            ForEach(controller.entries) { entry in
                ShelfRow(controller: controller, thumbnails: controller.thumbnails, entry: entry, selected: controller.selectedID == entry.id)
                    .overlay(ShelfDragHandle(controller: controller, entryID: entry.id, quickLook: quickLook))
            }
        }
    }
}

/// One entry: its picture, its name and what it is.
private struct ShelfRow: View {
    @ObservedObject var controller: DropShelfController
    @ObservedObject var thumbnails: ShelfThumbnails
    let entry: ShelfEntry
    let selected: Bool

    var body: some View {
        HStack(spacing: Space.s) {
            picture
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title()).font(.role(.secondary, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.role(.detail)).foregroundStyle(Ink.tertiary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if entry.pinned {
                Image(systemName: "pin.fill").font(.role(.caption)).foregroundStyle(Brand.accent).accessibilityLabel(String(localized: "Pinned"))
            }
        }
        .padding(.horizontal, Space.s)
        .frame(height: DropShelfStyle.rowHeight)
        .background(selected ? Fill.selected : Fill.card, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
    }

    @ViewBuilder private var picture: some View {
        ZStack(alignment: .bottomTrailing) {
            switch entry.kind {
            case .files, .image:
                if let url = controller.urls(of: entry).first {
                    Image(nsImage: thumbnails.image(for: url.path)).resizable().aspectRatio(contentMode: .fit)
                }
            case .text:
                Image(systemName: "text.alignleft").font(.role(.emphasis)).foregroundStyle(Ink.secondary)
            case .link:
                Image(systemName: "link").font(.role(.emphasis)).foregroundStyle(Ink.secondary)
            }
            if entry.isStack {
                Text(verbatim: "\(entry.files.count)").font(.role(.caption, weight: .bold)).foregroundStyle(Ink.onAccent)
                    .padding(.horizontal, Space.xs).background(Brand.accent, in: Capsule())
            }
        }
        .frame(width: DropShelfStyle.thumbnail, height: DropShelfStyle.thumbnail)
    }

    private var detail: String {
        switch entry.kind {
        case .files:
            if entry.isStack { return String(localized: "\(entry.files.count) items") }
            return entry.files.first.map { ($0.path as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~") } ?? ""
        case .image:
            return String(localized: "Image without a file")
        case .text:
            return String(localized: "Text, \(entry.text?.count ?? 0) characters")
        case .link:
            return String(localized: "Link")
        }
    }
}

/// An AppKit view over a row: SwiftUI's drag gives one item, while a stack has to carry every
/// file, and the end of the drag says whether another app took it (then the entry leaves the shelf).
private struct ShelfDragHandle: NSViewRepresentable {
    let controller: DropShelfController
    let entryID: UUID
    let quickLook: (UUID) -> Void

    func makeNSView(context: Context) -> ShelfDragView { ShelfDragView(controller: controller, entryID: entryID, quickLook: quickLook) }

    func updateNSView(_ view: ShelfDragView, context: Context) {
        view.entryID = entryID
    }
}

final class ShelfDragView: NSView, NSDraggingSource {
    private let controller: DropShelfController
    var entryID: UUID
    private let quickLook: (UUID) -> Void
    private var downEvent: NSEvent?
    private var dragged = false

    @MainActor init(controller: DropShelfController, entryID: UUID, quickLook: @escaping (UUID) -> Void) {
        self.controller = controller
        self.entryID = entryID
        self.quickLook = quickLook
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragged = false
        MainActor.assumeIsolated {
            controller.selectedID = entryID
            if event.clickCount == 2 { controller.open(entryID) }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragged, let downEvent else { return }
        let start = downEvent.locationInWindow, now = event.locationInWindow
        guard hypot(now.x - start.x, now.y - start.y) > 3 else { return }
        dragged = true
        MainActor.assumeIsolated {
            let writers = controller.writers(for: entryID)
            guard !writers.isEmpty else { return }
            let image = snapshot()
            let items: [NSDraggingItem] = writers.enumerated().map { index, writer in
                let item = NSDraggingItem(pasteboardWriter: writer)
                let offset = CGFloat(min(index, 3)) * 4
                item.setDraggingFrame(bounds.offsetBy(dx: offset, dy: -offset), contents: image)
                return item
            }
            controller.dragOutBegan()
            beginDraggingSession(with: items, event: downEvent, source: self)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller.selectedID = entryID
        return ShelfMenu.make(for: entryID, controller: controller, quickLook: quickLook)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let id = entryID
        MainActor.assumeIsolated { controller.dragOutEnded(id, operation: operation) }
    }

    /// The row as it looks, for the picture that follows the pointer.
    private func snapshot() -> NSImage {
        guard let row = superview, let rep = row.bitmapImageRepForCachingDisplay(in: row.bounds) else { return NSImage(size: bounds.size) }
        row.cacheDisplay(in: row.bounds, to: rep)
        let image = NSImage(size: row.bounds.size)
        image.addRepresentation(rep)
        return image
    }
}

/// What a right click on an entry offers.
@MainActor enum ShelfMenu {
    static func make(for id: UUID, controller: DropShelfController, quickLook: @escaping (UUID) -> Void) -> NSMenu? {
        guard let entry = controller.entry(id) else { return nil }
        let menu = NSMenu()
        func add(_ title: String, _ run: @escaping @MainActor () -> Void) {
            let item = NSMenuItem(title: title, action: #selector(MenuAction.run(_:)), keyEquivalent: "")
            let action = MenuAction(run)
            item.target = action
            item.representedObject = action
            menu.addItem(item)
        }
        if !controller.urls(of: entry).isEmpty {
            add(String(localized: "Quick Look")) { quickLook(id) }
            add(String(localized: "Open")) { controller.open(id) }
            add(String(localized: "Show in Finder")) { controller.reveal(id) }
        } else if entry.kind == .link {
            add(String(localized: "Open")) { controller.open(id) }
        }
        add(String(localized: "Copy")) { controller.copy(id) }
        menu.addItem(.separator())
        add(entry.pinned ? String(localized: "Unpin") : String(localized: "Pin")) { controller.setPinned(id, !entry.pinned) }
        if entry.isStack { add(String(localized: "Split Stack")) { controller.unstack(id) } }
        add(String(localized: "Remove from Shelf")) { controller.remove(id, undoable: true) }
        return menu
    }
}
