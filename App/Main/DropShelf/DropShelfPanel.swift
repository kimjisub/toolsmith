import AppKit
import Quartz
import SwiftUI
import ToolsmithKit

/// The shelf's window at the edge of the screen. It floats over every app and space without taking
/// the app in front away (dragging from Finder keeps working). Brought out by a drag, it goes away
/// a moment after the drag ends unless the pointer is on it; brought out by hand (menu bar,
/// launcher, shortcut) it stays until put away.
@MainActor final class DropShelfPanel: NSPanel {
    static let size = NSSize(width: 300, height: 460)
    static let margin: CGFloat = 8
    /// How close to the screen's edge a drag must come when the shelf waits for the edge.
    static let edgeZone: CGFloat = 6

    private let controller: DropShelfController
    private var shownByDrag = false
    private var dragInProgress = false
    private var hideWork: DispatchWorkItem?
    private let quickLook = ShelfQuickLook()

    var isShown: Bool { isVisible }

    init(controller: DropShelfController) {
        self.controller = controller
        super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow

        let target = ShelfDropTarget(controller: controller)
        let host = NSHostingView(rootView: DropShelfWindowView(controller: controller, close: { [weak self] in self?.hide() },
                                                               quickLook: { [weak self] id in self?.quickLook(id) })
            .environment(\.locale, .app))
        host.translatesAutoresizingMaskIntoConstraints = false
        target.addSubview(host)
        NSLayoutConstraint.activate([host.leadingAnchor.constraint(equalTo: target.leadingAnchor), host.trailingAnchor.constraint(equalTo: target.trailingAnchor),
                                     host.topAnchor.constraint(equalTo: target.topAnchor), host.bottomAnchor.constraint(equalTo: target.bottomAnchor)])
        target.onExit = { [weak self] in self?.pointerLeft() }
        contentView = target
    }

    override var canBecomeKey: Bool { true }

    // MARK: Coming and going

    /// By hand: stays until put away.
    func show(near point: NSPoint? = nil) {
        shownByDrag = false
        present(near: point ?? NSEvent.mouseLocation)
        makeKey()
    }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func hide() {
        hideWork?.cancel()
        shownByDrag = false
        controller.endUndo()
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().orderOut(nil) }
        orderOut(nil)
    }

    func dragStarted(at point: NSPoint) {
        dragInProgress = true
        guard !isVisible, controller.options.trigger == .dragStart else { return }
        shownByDrag = true
        present(near: point)
    }

    func dragMoved(to point: NSPoint) {
        guard !isVisible, controller.options.trigger == .dragToEdge,
              let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else { return }
        let atEdge = controller.options.side == .right ? point.x >= screen.frame.maxX - Self.edgeZone : point.x <= screen.frame.minX + Self.edgeZone
        guard atEdge else { return }
        shownByDrag = true
        present(near: point)
    }

    func dragEnded() {
        dragInProgress = false
        guard shownByDrag else { return }
        scheduleHide(after: 1.2)
    }

    /// The last entry was dragged out: a shelf that came out for a drag goes.
    func emptiedByDragOut() {
        guard shownByDrag || controller.entries.isEmpty else { return }
        scheduleHide(after: 0.4)
    }

    private func pointerLeft() {
        guard shownByDrag, !dragInProgress else { return }
        scheduleHide(after: 0.8)
    }

    private func scheduleHide(after seconds: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isVisible, !self.dragInProgress, !self.controller.draggingOut else { return }
            // The pointer on the shelf keeps it out; leaving it starts the wait again.
            if NSMouseInRect(NSEvent.mouseLocation, self.frame, false) { return }
            self.hide()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func present(near point: NSPoint) {
        hideWork?.cancel()
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let height = min(Self.size.height, visible.height - Self.margin * 2)
        let x = controller.options.side == .right ? visible.maxX - Self.size.width - Self.margin : visible.minX + Self.margin
        setFrame(NSRect(x: x, y: visible.midY - height / 2, width: Self.size.width, height: height), display: true)
        controller.refresh()
        orderFrontRegardless()
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let selected = controller.selectedID
        switch event.keyCode {
        case 53: hide()                                                       // esc
        case 49: if let selected { quickLook(selected) }                      // space
        case 51, 117: if let selected { controller.remove(selected, undoable: true) } // delete, forward delete
        case 36: if let selected { controller.open(selected) }                // return
        case 125, 126: moveSelection(by: event.keyCode == 125 ? 1 : -1)       // down, up
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // ⌘Z
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.keyCode == 6, controller.beforeRemoval != nil else {
            return super.performKeyEquivalent(with: event)
        }
        controller.undoRemoval()
        return true
    }

    private func moveSelection(by step: Int) {
        let ids = controller.entries.map(\.id)
        guard !ids.isEmpty else { return }
        let index = controller.selectedID.flatMap(ids.firstIndex(of:)) ?? (step > 0 ? -1 : ids.count)
        controller.selectedID = ids[min(max(index + step, 0), ids.count - 1)]
    }

    // MARK: Quick Look

    func quickLook(_ id: UUID) {
        guard let entry = controller.entry(id) else { return }
        let urls = controller.urls(of: entry)
        guard !urls.isEmpty else { return }
        quickLook.urls = urls
        if !isVisible { show() }
        makeKey()
        let panel = QLPreviewPanel.shared()!
        if panel.isVisible { panel.reloadData() } else { panel.makeKeyAndOrderFront(nil) }
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = quickLook
        panel.delegate = quickLook
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }
}

/// The files Quick Look shows.
final class ShelfQuickLook: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    var urls: [URL] = []

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { urls[index] as NSURL }
}

/// The shelf window's content view: it takes drops for the whole window and lights the shelf while
/// something is over it. A drag that started in the shelf itself is refused, so dropping an entry
/// back does not count as taking it out.
final class ShelfDropTarget: NSView {
    private let controller: DropShelfController
    var onExit: () -> Void = {}
    private var tracking: NSTrackingArea?

    @MainActor init(controller: DropShelfController) {
        self.controller = controller
        super.init(frame: .zero)
        registerForDraggedTypes(ShelfPasteboard.acceptedTypes)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseExited(with event: NSEvent) {
        MainActor.assumeIsolated { onExit() }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil else { return [] }
        MainActor.assumeIsolated { controller.isTargeted = true }
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingSource == nil ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        MainActor.assumeIsolated {
            controller.isTargeted = false
            onExit()
        }
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        MainActor.assumeIsolated {
            controller.isTargeted = false
            return sender.draggingSource == nil && controller.add(from: sender.draggingPasteboard)
        }
    }
}
