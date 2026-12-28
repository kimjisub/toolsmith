import Combine
import Foundation
import IOKit.ps
import ToolsmithKit

/// macOS's energy mode for the power source in use: read with `pmset`, set by the administrator
/// helper that also keeps the charge limit. An older helper is replaced first, on the way.
@MainActor final class EnergyController: ObservableObject {
    enum Access { case ready, notInstalled, needsApproval, unsupportedBuild }

    /// Empty until read, and on a Mac with no energy modes.
    @Published private(set) var choices: [EnergyMode] = []
    @Published private(set) var mode: EnergyMode?
    @Published private(set) var onAdapter = true
    @Published private(set) var access = Access.notInstalled
    @Published private(set) var busy = false
    /// The modes on offer changed (the launcher's commands follow).
    var onChoicesChanged: () -> Void = {}

    private let helper = ChargeController()
    private var powerSource: CFRunLoopSource?

    func start() {
        refresh()
        guard powerSource == nil else { return }
        // Plugged in or out: the other source's mode counts now.
        powerSource = IOPSCreateLimitedPowerNotification({ context in
            guard let context else { return }
            let energy = Unmanaged<EnergyController>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { energy.refresh() }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
    }

    func stop() {
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        powerSource = nil
        helper.stop()
    }

    func refresh() { Task { await reload() } }

    private func reload() async {
        updateAccess()
        let read = await Task.detached { (BatteryReader.energyModeChoices(), BatteryReader.energyMode()) }.value
        onAdapter = BatteryReader.battery()?.onAdapter ?? true
        mode = read.0.isEmpty ? nil : read.1 ?? .automatic
        if choices != read.0 {
            choices = read.0
            onChoicesChanged()
        }
    }

    private func updateAccess() {
        guard CodeSigning.isSignedByAppTeam else { access = .unsupportedBuild; return }
        access = helper.helperEnabled ? .ready : helper.helperNeedsApproval ? .needsApproval : .notInstalled
    }

    func installHelper() {
        helper.install()
        updateAccess()
    }

    func openLoginItems() { helper.openLoginItems() }

    /// nil when it is set, or why not, in words for the user.
    func set(_ next: EnergyMode) async -> String? {
        updateAccess()
        switch access {
        case .ready: break
        case .unsupportedBuild: return String(localized: "This build of the app can’t change the energy mode.")
        case .notInstalled, .needsApproval: return String(localized: "Changing the energy mode needs the helper. Set it up in Settings → Quick Switches.")
        }
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        if let version = await helper.helperVersion(), version < ChargeHelperIdentity.energyModeVersion {
            await withCheckedContinuation { continuation in helper.updateHelper { continuation.resume() } }
        }
        await reload()
        let failure = await helper.setEnergyMode(next, onAdapter: onAdapter)
        await reload()
        // What macOS reports afterwards is what counts, not the tool's word.
        if failure == nil, mode == next { return nil }
        return String(localized: "Couldn’t change the energy mode. Try again, or change it in System Settings → Battery.")
    }
}
