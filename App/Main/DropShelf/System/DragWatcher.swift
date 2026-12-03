import AppKit

/// Tells when something starts being dragged anywhere on the Mac, where it goes and when it is let
/// go. A drag writes the drag pasteboard, so a pasteboard that changed while the mouse button is
/// down means a drag began (dragging a window or selecting text with the mouse writes nothing).
/// Global mouse monitors need no permission.
@MainActor final class DragWatcher {
    var onStart: (NSPoint) -> Void = { _ in }
    var onMove: (NSPoint) -> Void = { _ in }
    var onEnd: () -> Void = {}
    /// A drag this app started (out of the shelf) is not reported.
    var isOwnDrag: () -> Bool = { false }

    private var monitors: [Any] = []
    private var seenCount = NSPasteboard(name: .drag).changeCount
    private var dragging = false
    private var checkedThisPress = false

    func start() {
        guard monitors.isEmpty else { return }
        seenCount = NSPasteboard(name: .drag).changeCount
        let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
        }) { monitors.append(global) }
        // Over this app's own windows (the shelf) events are local.
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
            return event
        }) { monitors.append(local) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        dragging = false
        checkedThisPress = false
    }

    private func handle(_ type: NSEvent.EventType) {
        switch type {
        case .leftMouseDragged:
            let point = NSEvent.mouseLocation
            if dragging {
                onMove(point)
            } else if !checkedThisPress {
                // A drag writes the pasteboard once it has moved a few points, so the count is read
                // on each move until it changes or the button comes up. Once it has changed this
                // press (an own drag included) it is not read again.
                let count = NSPasteboard(name: .drag).changeCount
                guard count != seenCount else { return }
                seenCount = count
                checkedThisPress = true
                guard !isOwnDrag() else { return }
                dragging = true
                onStart(point)
            }
        case .leftMouseUp:
            seenCount = NSPasteboard(name: .drag).changeCount
            checkedThisPress = false
            if dragging {
                dragging = false
                onEnd()
            }
        default:
            break
        }
    }
}
