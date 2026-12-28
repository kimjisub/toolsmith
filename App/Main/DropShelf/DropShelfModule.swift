import AppKit
import Combine
import SwiftUI
import ToolsmithKit

/// Drop Shelf: a shelf at the edge of the screen that comes out when something is dragged. Files,
/// folders, text, links and images wait on it until they are dragged where they go. Files stay
/// where they are (the shelf holds references that follow moves); what came without a file is kept
/// in the shelf's folder. Switched off, the drag watching stops and the shelf is put away; its
/// entries stay for next time.
@MainActor final class DropShelfModule: AppModule {
    nonisolated static let screenID = "dropShelf"
    nonisolated static let descriptor = ModuleDescriptor(
        id: screenID, title: String(localized: "Drop Shelf"),
        summary: String(localized: "A shelf at the screen's edge that comes out when you drag, to hold files and text until you drag them where they go"),
        symbol: "tray.and.arrow.down.fill", tint: .blue, defaultEnabled: false,
        menuBarItems: [MenuBarItemDescriptor(id: "dropShelf.count", moduleID: screenID, title: String(localized: "Drop Shelf"), symbol: "tray",
                                             styles: [.icon, .iconAndValue], defaultStyle: .iconAndValue, defaultVisible: true)])
    var descriptor: ModuleDescriptor { Self.descriptor }

    private unowned let host: ModuleHost
    let controller: DropShelfController
    let panel: DropShelfPanel
    private let watcher = DragWatcher()
    private let commands: DropShelfCommandSource
    private var quitting: AnyCancellable?

    init(host: ModuleHost) {
        self.host = host
        controller = DropShelfController(store: DropShelfStore(directory: SettingsStore.supportDirectory.appendingPathComponent("dropshelf", isDirectory: true)))
        panel = DropShelfPanel(controller: controller)
        commands = DropShelfCommandSource()
        commands.toggle = { [weak self] in self?.panel.toggle() }
        commands.clear = { [weak self] in self?.controller.clear(keepPinned: true) }
        commands.addClipboard = { [weak self] in self?.addClipboard() }
        controller.onDraggedOut = { [weak self] in self?.panel.emptiedByDragOut() }
        watcher.onStart = { [weak self] point in self?.panel.dragStarted(at: point) }
        watcher.onMove = { [weak self] point in self?.panel.dragMoved(to: point) }
        watcher.onEnd = { [weak self] in self?.panel.dragEnded() }
        watcher.isOwnDrag = { [weak self] in self?.controller.draggingOut ?? false }
    }

    var commandSources: [CommandSource] { [commands] }
    var defaultHotkeys: [String: KeyCombo] { DropShelfCommandSource.defaultHotkeys }

    var appMenuItems: [AppMenuEntry] {
        [AppMenuEntry(title: String(localized: "Drop Shelf"), symbol: "tray") { [weak self] in self?.panel.show() }]
    }

    var menuBarItems: [MenuBarItem] {
        let changes = controller.$entries.map { _ in () }.eraseToAnyPublisher()
        let descriptor = Self.descriptor.menuBarItems[0]
        return [MenuBarItem(descriptor: descriptor, glyph: { [controller] style in Self.glyph(count: controller.entries.count, style: style) },
                            changes: changes, click: { [weak host] frame in host?.openPanel(Self.screenID, below: frame) })]
    }

    /// A tray, full when something is on the shelf; with the value, how many entries.
    private static func glyph(count: Int, style: MenuBarStyle) -> MenuBarGlyph {
        let symbol = count == 0 ? "tray" : "tray.full.fill"
        let spoken = count == 0 ? String(localized: "Drop Shelf is empty") : String(localized: "Drop Shelf, \(count) items")
        guard style == .iconAndValue, count > 0 else { return MenuBarGlyph(pieces: [.symbol(symbol)], spoken: spoken) }
        return MenuBarGlyph(pieces: [.symbol(symbol), .text("\(count)")], spoken: spoken)
    }

    var panelScreens: [PanelScreen] {
        [PanelScreen(id: Self.screenID, title: String(localized: "Drop Shelf"), symbol: Self.descriptor.symbol, settings: .module(Self.screenID),
                     content: { [weak self] in
                         guard let self else { return AnyView(EmptyView()) }
                         return AnyView(DropShelfPanelScreen(controller: self.controller,
                                                             showAtEdge: { [weak self] in
                                                                 self?.host.closePanel()
                                                                 self?.panel.show()
                                                             },
                                                             quickLook: { [weak self] id in
                                                                 self?.host.closePanel()
                                                                 self?.panel.quickLook(id)
                                                             }))
                     },
                     onShow: { [weak self] _ in self?.controller.refresh() },
                     onHide: { [weak self] in self?.controller.endUndo() })]
    }

    func settingsGroups(in environment: AppEnvironment) -> AnyView? {
        AnyView(DropShelfSettingsGroups(controller: controller))
    }

    func start() {
        controller.refresh()
        watcher.start()
        // What was taken off and could still be brought back does not stay on disk after the app quits.
        quitting = NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.controller.endUndo() } }
    }

    func stop() {
        watcher.stop()
        quitting = nil
        panel.hide()
        host.closePanel()
        controller.thumbnails.clear()
    }

    private func addClipboard() {
        if controller.addClipboard() {
            panel.show()
        } else {
            host.notify(String(localized: "The clipboard holds nothing the shelf can take."), tone: .info)
        }
    }
}

/// The menu bar panel's shelf screen: the same entries, and the way to bring the shelf out at the screen's edge.
struct DropShelfPanelScreen: View {
    @ObservedObject var controller: DropShelfController
    let showAtEdge: () -> Void
    let quickLook: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if controller.entries.isEmpty {
                EmptyState(symbol: "tray", title: String(localized: "The Shelf Is Empty"),
                           detail: String(localized: "Drag anything and the shelf comes out at the edge of the screen. Drop it there."))
            } else {
                ScrollView {
                    DropShelfList(controller: controller, quickLook: quickLook)
                }
                .scrollIndicators(.never)
                .frame(maxHeight: DropShelfStyle.listMaxHeight)
                .fixedSize(horizontal: false, vertical: true)
            }
            if controller.removedCount > 0 { DropShelfUndoRow(controller: controller) }
            HStack(spacing: Space.s) {
                RowButton(String(localized: "Show at Screen Edge"), action: showAtEdge)
                Spacer()
                if controller.entries.contains(where: { !$0.pinned }) {
                    RowButton(String(localized: "Clear Shelf")) { controller.clear(keepPinned: true, undoable: true) }
                }
            }
        }
        .padding(Space.m)
        .foregroundStyle(Ink.primary)
    }
}
