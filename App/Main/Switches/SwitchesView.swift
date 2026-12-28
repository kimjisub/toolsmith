import SwiftUI
import ToolsmithKit

/// The panel's page: one row per switch.
struct SwitchesPanelScreen: View {
    let module: SwitchesModule
    @ObservedObject var settings: SettingsStore

    var body: some View {
        SwitchesRows(settings: settings, awake: module.awake, energy: module.energy,
                     setEnergy: { module.setEnergy($0) }, clean: { module.clean() })
            .padding(Space.m)
    }

    static func symbol(_ mode: EnergyMode) -> String {
        switch mode {
        case .automatic: return "bolt.badge.automatic"
        case .low: return "leaf"
        case .high: return "bolt.fill"
        }
    }
}

struct SwitchesRows: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var awake: AwakeController
    @ObservedObject var energy: EnergyController
    let setEnergy: (EnergyMode) -> Void
    let clean: () -> Void

    var body: some View {
        Card {
            VStack(spacing: 0) {
                awakeRow
                if !energy.choices.isEmpty {
                    separator
                    energyRow
                }
                separator
                SwitchRow(symbol: "sparkles", title: String(localized: "Clean Screen"), detail: String(localized: "Black screen, locked keyboard")) {
                    RowButton(String(localized: "Start"), action: clean)
                }
                .padding(.bottom, Space.s)
            }
        }
    }

    private var separator: some View { Line.subtle.frame(height: 1).padding(.leading, Space.huge) }

    private var awakeRow: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SwitchRow(symbol: awake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer", title: String(localized: "Keep Awake"), detail: SwitchesText.awake(awake.session)) {
                RowSwitch(title: String(localized: "Keep Awake"), isOn: Binding(
                    get: { awake.isOn },
                    set: { $0 ? awake.turnOn(settings.settings.awakeDuration) : awake.turnOff() }))
            }
            HStack(spacing: Space.s) {
                Text("Duration").font(.role(.detail)).foregroundStyle(Ink.tertiary)
                Spacer(minLength: Space.s)
                AwakeDurationMenu(settings: settings, awake: awake)
            }
            .padding(.leading, Space.huge).padding(.trailing, Space.m).padding(.bottom, Space.m)
        }
    }

    private var energyRow: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SwitchRow(symbol: SwitchesPanelScreen.symbol(energy.mode ?? .automatic), title: String(localized: "Energy Mode"),
                      detail: energy.onAdapter ? String(localized: "On the power adapter") : String(localized: "On the battery")) {
                if energy.busy { Spinner() } else if energy.access != .ready, let mode = energy.mode {
                    Text(mode.label).font(.role(.secondary)).foregroundStyle(Ink.secondary)
                }
            }
            EnergyModePicker(energy: energy, setEnergy: setEnergy)
                .padding(.leading, Space.huge).padding(.trailing, Space.m).padding(.bottom, Space.m)
        }
    }
}

/// How long; changing it while the Mac is kept awake starts the new time now.
struct AwakeDurationMenu: View {
    @ObservedObject var settings: SettingsStore
    let awake: AwakeController

    var body: some View {
        RowMenu(title: String(localized: "Duration"), selection: Binding(
            get: { settings.settings.awakeDuration },
            set: { next in
                settings.update { $0.awakeDuration = next }
                if awake.isOn { awake.turnOn(next) }
            }), options: AwakeDuration.allCases) { $0.label() }
    }
}

/// The modes side by side, or what is missing before they can be changed.
struct EnergyModePicker: View {
    @ObservedObject var energy: EnergyController
    let setEnergy: (EnergyMode) -> Void

    var body: some View {
        switch energy.access {
        case .ready:
            Segmented(title: String(localized: "Energy Mode"), selection: Binding(get: { energy.mode ?? .automatic }, set: setEnergy),
                      options: energy.choices) { $0.label }
                .disabled(energy.busy)
        case .notInstalled:
            missing(String(localized: "Changing it needs the administrator helper."), button: String(localized: "Install"), run: energy.installHelper)
        case .needsApproval:
            missing(String(localized: "Allow the helper in System Settings → Login Items."), button: String(localized: "Open"), run: energy.openLoginItems)
        case .unsupportedBuild:
            missing(String(localized: "This build of the app can’t change the energy mode."), button: nil, run: {})
        }
    }

    private func missing(_ text: String, button: String?, run: @escaping () -> Void) -> some View {
        HStack(spacing: Space.s) {
            Text(text).font(.role(.detail)).foregroundStyle(Ink.tertiary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s)
            if let button { RowButton(button, action: run) }
        }
    }
}

/// A symbol, a name with its state under it, and the control.
private struct SwitchRow<Control: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol).font(.role(.heading)).foregroundStyle(Ink.primary).frame(width: IconSize.tile)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.role(.body, weight: .medium))
                Text(detail).font(.role(.detail)).foregroundStyle(Ink.tertiary).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            control
        }
        .padding(.horizontal, Space.m)
        .padding(.top, Space.m)
        .padding(.bottom, Space.xs)
    }
}

struct SwitchesSettingsGroups: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var awake: AwakeController
    @ObservedObject var energy: EnergyController
    let setEnergy: (EnergyMode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            SettingsSection(title: String(localized: "Keep Awake"),
                            footer: String(localized: "Closing the lid still puts a MacBook to sleep. Keeping awake goes on when the app reopens and ends when the Mac restarts.")) {
                ToggleRow(title: String(localized: "Keep Awake"), detail: SwitchesText.awake(awake.session), isOn: Binding(
                    get: { awake.isOn },
                    set: { $0 ? awake.turnOn(settings.settings.awakeDuration) : awake.turnOff() }))
                SettingsRow(title: String(localized: "Duration")) { AwakeDurationMenu(settings: settings, awake: awake) }
                ToggleRow(title: String(localized: "Keep the Display On Too"), detail: String(localized: "When off, the display may turn off while the Mac keeps working"),
                          isOn: Binding(get: { settings.settings.awakeKeepsDisplay }, set: { awake.setKeepsDisplay($0) }))
            }
            if !energy.choices.isEmpty {
                SettingsSection(title: String(localized: "Energy Mode"),
                                footer: String(localized: "macOS keeps one mode for the power adapter and one for the battery. This changes the one in use now. The administrator helper that keeps the charge limit sets it.")) {
                    ContentRow { EnergyModePicker(energy: energy, setEnergy: setEnergy) }
                }
            }
        }
        .onAppear { energy.refresh() }
    }
}
