import Combine
import SwiftUI
import ToolsmithKit

/// Small switches for the Mac itself, together on one screen: keeping it awake, macOS's energy mode
/// and a black, locked screen to wipe. Switched off, the Mac may sleep again; the energy mode stays
/// as it was set, since it is macOS's setting.
@MainActor final class SwitchesModule: AppModule {
    nonisolated static let screenID = "switches"
    nonisolated static let descriptor = ModuleDescriptor(
        id: screenID, title: String(localized: "Quick Switches"),
        summary: String(localized: "Keep the Mac awake, change its energy mode, and lock the screen and keys to clean them"),
        symbol: "switch.2", tint: .teal, permissions: [.accessibility],
        menuBarItems: [MenuBarItemDescriptor(id: "switches.menu", moduleID: screenID, title: String(localized: "Quick Switches"), symbol: "switch.2",
                                             styles: [.icon], defaultVisible: false)])
    var descriptor: ModuleDescriptor { Self.descriptor }

    private unowned let host: ModuleHost
    let awake: AwakeController
    let energy = EnergyController()
    let cleaner = ScreenCleaner()
    private let commands = SwitchesCommandSource()
    private var relay: AnyCancellable?

    init(host: ModuleHost) {
        self.host = host
        awake = AwakeController(settings: host.settings)
        commands.module = self
        awake.onExpired = { [weak host] in host?.notify(String(localized: "The Mac may sleep again. The time you set is up."), tone: .info) }
        energy.onChoicesChanged = { [weak host] in host?.commandsChanged() }
    }

    var commandSources: [CommandSource] { [commands] }
    var isBusy: Bool { cleaner.isActive }

    var panelScreens: [PanelScreen] {
        [PanelScreen(id: Self.screenID, title: Self.descriptor.title, symbol: Self.descriptor.symbol, settings: .module(Self.screenID),
                     content: { [weak self] in
                         guard let self else { return AnyView(EmptyView()) }
                         return AnyView(SwitchesPanelScreen(module: self, settings: self.host.settings))
                     },
                     onShow: { [weak self] _ in self?.energy.refresh() })]
    }

    var menuBarItems: [MenuBarItem] {
        [MenuBarItem(descriptor: Self.descriptor.menuBarItems[0],
                     glyph: { [awake] _ in
                         // A full cup while the Mac is kept awake, so it is not forgotten.
                         awake.isOn ? MenuBarGlyph(pieces: [.symbol("cup.and.saucer.fill")], spoken: String(localized: "Keeping the Mac awake"))
                             : MenuBarGlyph(pieces: [.symbol(Self.descriptor.symbol)], spoken: Self.descriptor.title)
                     },
                     changes: awake.$session.map { _ in () }.receive(on: DispatchQueue.main).eraseToAnyPublisher(),
                     click: { [weak host] frame in host?.openPanel(Self.screenID, below: frame) })]
    }

    func settingsGroups(in environment: AppEnvironment) -> AnyView? {
        AnyView(SwitchesSettingsGroups(settings: environment.settings, awake: awake, energy: energy, setEnergy: { [weak self] in self?.setEnergy($0) }))
    }

    func start() {
        awake.start()
        energy.start()
        relay = awake.$session.map { $0 != nil }.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak host] _ in host?.commandsChanged() }
    }

    func stop() {
        relay = nil
        cleaner.stop()
        awake.stop()
        energy.stop()
    }

    // MARK: What the launcher does, saying how it went

    func keepAwake(_ duration: AwakeDuration) {
        awake.turnOn(duration)
        host.notify(awake.isOn ? SwitchesText.awake(awake.session) : String(localized: "Couldn’t keep the Mac awake."), tone: awake.isOn ? .done : .problem)
    }

    func toggleAwake() {
        guard awake.isOn else { return keepAwake(host.settings.settings.awakeDuration) }
        awake.turnOff()
        host.notify(String(localized: "The Mac may sleep again."), tone: .done)
    }

    /// `announce`: from the launcher, where nothing else shows the new mode.
    func setEnergy(_ mode: EnergyMode, announce: Bool = false) {
        Task {
            if let failure = await energy.set(mode) {
                host.notify(failure)
            } else if announce {
                host.notify(String(localized: "Energy mode: \(mode.label)"), tone: .done)
            }
        }
    }

    func clean() {
        host.dismissPanels()
        // The launcher and the panel fade out first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.cleaner.start() }
    }
}

enum SwitchesText {
    /// How long the Mac stays awake, in a sentence.
    static func awake(_ session: AwakeSession?) -> String {
        guard let session else { return String(localized: "Sleeps as set in macOS") }
        guard let until = session.until else { return String(localized: "Awake until you turn it off") }
        return String(localized: "Awake until \(until.formatted(Date.FormatStyle(locale: .app).hour().minute()))")
    }
}

/// The switches in the launcher.
@MainActor final class SwitchesCommandSource: CommandSource {
    static let section = CommandSection(id: "switches", title: String(localized: "Quick Switches"), order: 7)
    static let awakeID = "switches.awake"
    static let hourID = "switches.awake.hour"
    static let cleanID = "switches.clean"
    weak var module: SwitchesModule?

    nonisolated func commands() -> [Command] {
        MainActor.assumeIsolated {
            guard let module else { return [] }
            let words = ["awake", "caffeine", "sleep", "잠자기 방지", "카페인", "잠들지 않기"] // not localized: search words
            let toggle = module.awake.isOn
                ? Command(id: Self.awakeID, localizedTitle: "Stop Keeping Awake", subtitle: nil, keywords: words, section: Self.section,
                          icon: .symbol("cup.and.saucer"), hotkeyID: Self.awakeID, run: { [weak module] in module?.toggleAwake() })
                : Command(id: Self.awakeID, localizedTitle: "Keep Awake", subtitle: nil, keywords: words, section: Self.section,
                          icon: .symbol("cup.and.saucer.fill"), hotkeyID: Self.awakeID, run: { [weak module] in module?.toggleAwake() })
            return [
                toggle,
                Command(id: Self.hourID, localizedTitle: "Keep Awake for 1 Hour", subtitle: nil, keywords: words, section: Self.section,
                        icon: .symbol("cup.and.saucer.fill"), hotkeyID: Self.hourID, run: { [weak module] in module?.keepAwake(.hour) }),
                energy(.automatic, "Energy Mode: Automatic", module),
                energy(.low, "Energy Mode: Low Power", module),
                energy(.high, "Energy Mode: High Power", module),
                Command(id: Self.cleanID, localizedTitle: "Clean Screen", subtitle: nil, keywords: ["clean", "wipe", "keyboard", "청소", "닦기", "키보드 잠금"],
                        section: Self.section, icon: .symbol("sparkles"), hotkeyID: Self.cleanID, run: { [weak module] in module?.clean() }),
            ]
        }
    }

    private func energy(_ mode: EnergyMode, _ title: LocalizedStringResource, _ module: SwitchesModule) -> Command {
        let id = "switches.energy.\(mode)"
        return Command(id: id, localizedTitle: title, subtitle: nil, keywords: ["energy", "power", "battery", "전원", "에너지", "저전력", "고성능"],
                       section: Self.section, icon: .symbol(SwitchesPanelScreen.symbol(mode)), hotkeyID: id,
                       isListed: module.energy.choices.contains(mode), run: { [weak module] in module?.setEnergy(mode, announce: true) })
    }
}
