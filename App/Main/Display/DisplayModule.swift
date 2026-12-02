import Combine
import SwiftUI
import ToolsmithKit

/// Displays: each display's size (HiDPI too, also the ones System Settings hides), refresh rate,
/// turning, the main display, mirroring and switching a display off; brightness, contrast and
/// volume of monitors over DDC; virtual displays; and drawing a monitor at any size through a
/// HiDPI virtual display. Switched off, the virtual displays are unplugged, scaling ends, the
/// displays it switched off come back and the picture's darkening is undone. Accessibility is asked
/// for only when the brightness keys are turned on, so it is not listed as the module's permission.
@MainActor final class DisplayModule: AppModule {
    nonisolated static let screenID = "display"
    nonisolated static let descriptor = ModuleDescriptor(
        id: screenID, title: String(localized: "Displays"),
        summary: String(localized: "Change each display's size, refresh rate and brightness, and add virtual displays"),
        symbol: "display", tint: .indigo, defaultEnabled: false,
        menuBarItems: [MenuBarItemDescriptor(id: "display.menu", moduleID: screenID, title: String(localized: "Displays"), symbol: "display",
                                             styles: [.icon], defaultVisible: true)])
    var descriptor: ModuleDescriptor { Self.descriptor }

    private unowned let host: ModuleHost
    let controller: DisplayController

    init(host: ModuleHost) {
        self.host = host
        controller = DisplayController(store: DisplayConfigStore(fileURL: SettingsStore.supportDirectory
            .appendingPathComponent("display", isDirectory: true).appendingPathComponent("display.json")))
    }

    var panelScreens: [PanelScreen] {
        [PanelScreen(id: Self.screenID, title: String(localized: "Displays"), symbol: Self.descriptor.symbol, width: DisplayStyle.width,
                     settings: .module(Self.screenID),
                     content: { [weak self] in
                         guard let self else { return AnyView(EmptyView()) }
                         return AnyView(DisplayPanelScreen(controller: self.controller))
                     },
                     onShow: { [weak self] _ in self?.controller.refreshAll() })]
    }

    var menuBarItems: [MenuBarItem] {
        [MenuBarItem(descriptor: Self.descriptor.menuBarItems[0],
                     glyph: { _ in MenuBarGlyph(pieces: [.symbol(Self.descriptor.symbol)], spoken: Self.descriptor.title) },
                     changes: Empty().eraseToAnyPublisher(),
                     click: { [weak host] frame in host?.openPanel(Self.screenID, below: frame) })]
    }

    var appMenuItems: [AppMenuEntry] {
        [AppMenuEntry(title: String(localized: "Displays"), symbol: "display") { [weak self] in self?.open() }]
    }

    func settingsGroups(in environment: AppEnvironment) -> AnyView? {
        AnyView(DisplaySettingsGroups(controller: controller))
    }

    func start() { controller.start() }

    func stop() {
        host.closePanel()
        controller.stop()
    }

    func open() {
        host.openPanel(Self.screenID, below: host.menuBarAnchor())
    }
}
