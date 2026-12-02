import AppKit
import Combine
import CoreGraphics
import ToolsmithKit

/// The displays and everything the module does to them, for the screen, the settings and the
/// command line alike. Runs only between `start()` and `stop()`: stopping unplugs the virtual
/// displays, ends scaling, switches back on the displays it switched off and puts the gamma back.
@MainActor final class DisplayController: ObservableObject {
    /// A size or refresh change that is put back unless kept, in case the monitor shows nothing.
    struct PendingChange: Equatable {
        let displayID: UInt32
        let previousModeID: Int32
        var secondsLeft: Int
    }

    struct Level: Equatable {
        var current: Int
        var maximum: Int
        var fraction: Double { maximum > 0 ? Double(current) / Double(maximum) : 0 }
    }

    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var pending: PendingChange?
    @Published private(set) var error: String?
    @Published private(set) var configuration: DisplayConfiguration
    @Published private(set) var brightnessKeysNeedAccess = false

    static let confirmSeconds = 15
    /// One press of a brightness key: 1/16, as macOS's own steps.
    static let keyStep = 1.0 / 16

    private let store: DisplayConfigStore
    private let ddc = DDCService()
    private let keys = BrightnessKeys()
    private var running = false
    private var virtuals: [UUID: VirtualDisplay] = [:]
    /// Monitor key -> the HiDPI virtual display it shows.
    private var scalers: [String: VirtualDisplay] = [:]
    /// Displays switched off by the module, as they were, so they can be switched on again.
    private var switchedOff: [UInt32: DisplayInfo] = [:]
    private var softwareLevels: [UInt32: Double] = [:]
    /// Names by monitor key, for while a monitor mirrors another and macOS gives it no name.
    private var names: [String: String] = [:]
    /// Whether each monitor can be turned, by key.
    private var rotatable: [String: Bool] = [:]
    private var askingRotatable = false
    private var levels: [String: [DDC.Feature: Level]] = [:]
    /// Times each monitor was asked for its DDC levels without an answer, and the ones being asked.
    private var ddcAttempts: [String: Int] = [:]
    private var ddcAsking: Set<String> = []
    private static let ddcTries = 3
    private var ddcWanted: [String: [DDC.Feature: Int]] = [:]
    private var ddcSending: Set<String> = []
    /// Levels read back after a first write that changed. The ones that did not are kept in the configuration.
    private var ddcVerified: Set<String> = []
    private var countdown: Task<Void, Never>?
    private var refreshQueued = false
    private var reconfigurationRegistered = false

    init(store: DisplayConfigStore) {
        self.store = store
        configuration = store.configuration
        keys.takesKeys = { [weak self] in self?.displayUnderPointerTakesKeys() ?? false }
        keys.step = { [weak self] up in self?.stepBrightnessUnderPointer(up: up) }
    }

    // MARK: Running

    /// Returns at once: plugging in the virtual displays (a third of a second each) and the first
    /// reading wait for the next turn of the main loop, so the app's start does not wait for them.
    func start() {
        guard !running else { return }
        running = true
        if !reconfigurationRegistered {
            CGDisplayRegisterReconfigurationCallback(Self.reconfigured, Unmanaged.passUnretained(self).toOpaque())
            reconfigurationRegistered = true
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running else { return }
            for spec in self.configuration.virtualDisplays where self.virtuals[spec.id] == nil { self.plugIn(spec) }
            self.updateBrightnessKeys()
            self.refresh()
            Task {
                await self.ddc.reload()
                self.readLevels()
                for spec in self.configuration.scaled { try? await self.startScaling(spec) }
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        if let pending { revert(pending) }
        countdown?.cancel()
        countdown = nil
        pending = nil
        keys.stop()
        if reconfigurationRegistered {
            CGDisplayRemoveReconfigurationCallback(Self.reconfigured, Unmanaged.passUnretained(self).toOpaque())
            reconfigurationRegistered = false
        }
        for id in switchedOff.keys { try? DisplaySystem.setEnabled(id, true) }
        switchedOff = [:]
        for key in Array(scalers.keys) { endScaling(key) }
        virtuals = [:]
        if !softwareLevels.isEmpty { PanelBrightness.restoreSoftware() }
        softwareLevels = [:]
        levels = [:]
        ddcAttempts = [:]
        displays = []
    }

    private static let reconfigured: CGDisplayReconfigurationCallBack = { _, flags, info in
        guard let info, !flags.contains(.beginConfigurationFlag) else { return }
        let controller = Unmanaged<DisplayController>.fromOpaque(info).takeUnretainedValue()
        DispatchQueue.main.async { MainActor.assumeIsolated { controller.queueRefresh(plugged: flags.contains(.addFlag) || flags.contains(.removeFlag)) } }
    }

    /// Displays change in bursts (one callback per display and step): read them once it settles.
    private func queueRefresh(plugged: Bool) {
        guard running else { return }
        if plugged { Task { await ddc.reload(); readLevels() } }
        guard !refreshQueued else { return }
        refreshQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            self.refreshQueued = false
            self.refreshAll()
        }
    }

    /// Reads the displays again, and asks monitors that have not answered over DDC once more.
    func refreshAll() {
        refresh()
        readLevels()
    }

    /// Reads the displays again.
    func refresh() {
        guard running else { return }
        let virtualNames = Dictionary(uniqueKeysWithValues: configuration.virtualDisplays.compactMap { spec in
            virtuals[spec.id].map { ($0.displayID, spec.name) }
        })
        let scalerIDs = Dictionary(uniqueKeysWithValues: scalers.map { ($0.value.displayID, $0.key) })
        var list: [DisplayInfo] = []
        for id in DisplaySystem.onlineIDs() where scalerIDs[id] == nil {
            var info = DisplaySystem.info(id, virtualNames: virtualNames)
            if virtualNames[id] == nil {
                if let name = DisplaySystem.screenName(of: id) { names[info.key] = name } else if let name = names[info.key] { info.name = name }
            }
            info.virtualID = configuration.virtualDisplays.first { virtuals[$0.id]?.displayID == id }?.id
            if let scaler = scalers[info.key], info.mirrorOf == scaler.displayID {
                info.mirrorOf = nil
                info.scaledTo = configuration.scaled.first { $0.displayKey == info.key }?.size
                info.isMain = CGDisplayIsMain(scaler.displayID) != 0
            } else if let master = info.mirrorOf, let key = scalerIDs[master] {
                // Mirrors a scaled monitor's picture: show it as mirroring the monitor.
                info.mirrorOf = list.first { $0.key == key }?.id ?? DisplaySystem.onlineIDs().first { DisplaySystem.key(of: $0) == key }
            }
            info.canRotate = rotatable[info.key] ?? false
            fillLevels(&info)
            list.append(info)
        }
        askRotatable(list)
        switchedOff = switchedOff.filter { id, _ in !list.contains { $0.id == id } }
        list += switchedOff.values.sorted { $0.id < $1.id }
        displays = list.sorted { a, b in
            if a.isMain != b.isMain { return a.isMain }
            if a.kind != b.kind { return a.kind == .builtIn || (a.kind == .external && b.kind == .virtual) }
            return (a.originX, a.originY) < (b.originX, b.originY)
        }
    }

    /// Whether each display can be turned, asked once per display after the list is shown (MonitorPanel is slow to ask).
    private func askRotatable(_ list: [DisplayInfo]) {
        let unknown = list.filter { $0.isEnabled && rotatable[$0.key] == nil }
        guard !unknown.isEmpty, !askingRotatable else { return }
        askingRotatable = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            for display in unknown { self.rotatable[display.key] = PrivateDisplayCalls.canRotate(display.id) }
            self.askingRotatable = false
            self.refresh()
        }
    }

    private func fillLevels(_ info: inout DisplayInfo) {
        let id = info.id
        switch info.kind {
        case .builtIn:
            info.brightness = PanelBrightness.builtIn(id)
            info.brightnessMethod = info.brightness == nil ? nil : .builtIn
        case .external:
            if let brightness = levels[info.key]?[.brightness] {
                info.brightness = brightness.fraction
                info.brightnessMethod = .ddc
            } else if ddcAttempts[info.key, default: 0] > 0 {
                // Not answered over DDC (yet): darken the picture instead. Before the first answer, nothing.
                info.brightness = softwareLevels[id] ?? 1
                info.brightnessMethod = .software
            }
            info.contrast = levels[info.key]?[.contrast].map { Int(($0.fraction * 100).rounded()) }
            info.volume = levels[info.key]?[.volume].map { Int(($0.fraction * 100).rounded()) }
        case .virtual:
            break
        }
    }

    /// Asks each monitor without levels yet for them. A monitor that does not answer (no DDC, or
    /// busy while the arrangement changes) is asked again on the next refresh, up to `ddcTries` times.
    private func readLevels() {
        let keys = Set(DisplaySystem.onlineIDs().filter { CGDisplayIsBuiltin($0) == 0 && CGDisplayVendorNumber($0) != DisplaySystem.virtualVendor }
            .map(DisplaySystem.key(of:)))
        ddcAttempts = ddcAttempts.filter { keys.contains($0.key) }
        levels = levels.filter { keys.contains($0.key) }
        for key in keys where !ddcAsking.contains(key) && ddcAttempts[key, default: 0] < Self.ddcTries {
            let missing = DDC.Feature.allCases.filter { feature in
                levels[key]?[feature] == nil && !configuration.ignoredLevels.contains(DisplayConfiguration.levelToken(key: key, feature: feature))
            }
            guard !missing.isEmpty else { continue }
            ddcAsking.insert(key)
            Task {
                var found: [DDC.Feature: Level] = [:]
                for feature in missing {
                    if let value = await ddc.read(feature, key: key) { found[feature] = Level(current: value.current, maximum: value.maximum) }
                }
                ddcAsking.remove(key)
                guard running else { return }
                levels[key, default: [:]].merge(found) { _, new in new }
                refresh()
                if found.count < missing.count {
                    ddcAttempts[key, default: 0] += 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.readLevels() }
                }
            }
        }
    }

    func display(_ id: UInt32) -> DisplayInfo? { displays.first { $0.id == id } }

    // MARK: Size, refresh rate, turning, arrangement

    /// `confirm`: put a risky change back after `confirmSeconds` unless kept (the screen asks; the
    /// command line does not).
    func setMode(_ displayID: UInt32, modeID: Int32, confirm: Bool = true) throws {
        guard let display = display(displayID), let mode = display.modes.first(where: { $0.id == modeID }) else { throw DisplaySystem.Failure.noMode }
        // A scaled monitor's picture comes from its virtual display; its own mode stays as it is.
        if scalers[display.key] != nil {
            throw DisplaySystem.Failure.unavailable(String(localized: "Stop scaling this display before choosing a size."))
        }
        let previous = display.mode
        try run { try DisplaySystem.setMode(displayID, modeID: modeID) }
        if confirm, let previous, DisplayModeCatalog.needsConfirmation(from: previous, to: mode) {
            askToKeep(PendingChange(displayID: displayID, previousModeID: previous.id, secondsLeft: Self.confirmSeconds))
        }
    }

    func setSize(_ displayID: UInt32, size: DisplaySize, hiDPI: Bool?, hertz: Int?, confirm: Bool = true) throws {
        guard let display = display(displayID) else { throw DisplaySystem.Failure.noMode }
        guard let mode = DisplayModeCatalog.mode(in: display.modes, size: size, hiDPI: hiDPI, hertz: hertz, current: display.mode) else {
            throw DisplaySystem.Failure.noMode
        }
        try setMode(displayID, modeID: mode.id, confirm: confirm)
    }

    func setRefresh(_ displayID: UInt32, hertz: Int, confirm: Bool = true) throws {
        guard let display = display(displayID), let current = display.mode,
              let mode = DisplayModeCatalog.mode(in: display.modes, like: current, hertz: hertz) else { throw DisplaySystem.Failure.noMode }
        try setMode(displayID, modeID: mode.id, confirm: confirm)
    }

    func keep() {
        countdown?.cancel()
        countdown = nil
        pending = nil
    }

    private func revert(_ change: PendingChange) {
        try? DisplaySystem.setMode(change.displayID, modeID: change.previousModeID)
        refresh()
    }

    private func askToKeep(_ change: PendingChange) {
        countdown?.cancel()
        pending = change
        countdown = Task { [weak self] in
            for left in stride(from: Self.confirmSeconds - 1, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.pending?.displayID == change.displayID else { return }
                self.pending?.secondsLeft = left
            }
            guard let self, !Task.isCancelled, let pending = self.pending else { return }
            self.revert(pending)
            self.pending = nil
            self.countdown = nil
        }
    }

    func rotate(_ displayID: UInt32, degrees: Int) throws {
        try run { try DisplaySystem.rotate(displayID, degrees: degrees) }
    }

    func makeMain(_ displayID: UInt32) throws {
        guard let display = display(displayID) else { return }
        // A scaled monitor's picture is its virtual display.
        let target = scalers[display.key]?.displayID ?? displayID
        try run { try DisplaySystem.makeMain(target) }
    }

    /// Shows `master`'s picture on the display; nil stops.
    func mirror(_ displayID: UInt32, of master: UInt32?) throws {
        guard let display = display(displayID) else { return }
        if scalers[display.key] != nil {
            throw DisplaySystem.Failure.unavailable(String(localized: "Stop scaling this display before mirroring it."))
        }
        let source = master.flatMap { id in self.display(id).flatMap { scalers[$0.key]?.displayID } ?? id }
        try run { try DisplaySystem.mirror(displayID, of: source) }
    }

    func setEnabled(_ displayID: UInt32, _ on: Bool) throws {
        if on {
            try run { try DisplaySystem.setEnabled(displayID, true) }
            switchedOff[displayID] = nil
            refresh()
            return
        }
        guard let display = display(displayID), display.isEnabled else { return }
        guard displays.filter({ $0.isEnabled && $0.id != displayID && $0.kind != .virtual }).count > 0 || display.kind == .virtual else {
            throw DisplaySystem.Failure.unavailable(String(localized: "The last display stays on."))
        }
        try run { try DisplaySystem.setEnabled(displayID, false) }
        var off = display
        off.isEnabled = false
        off.isMain = false
        switchedOff[displayID] = off
        refresh()
    }

    /// Runs a change, keeping its error for the screen, and reads the displays again.
    private func run(_ change: () throws -> Void) throws {
        do {
            try change()
            error = nil
        } catch {
            self.error = error.localizedDescription
            throw error
        }
        refresh()
    }

    func clearError() { error = nil }

    // MARK: Brightness, contrast, volume

    func setBrightness(_ displayID: UInt32, _ value: Double) {
        guard let index = displays.firstIndex(where: { $0.id == displayID }), let method = displays[index].brightnessMethod else { return }
        let value = min(max(value, 0), 1)
        displays[index].brightness = value
        switch method {
        case .builtIn:
            PanelBrightness.setBuiltIn(displayID, value)
        case .ddc:
            let key = displays[index].key
            guard let level = levels[key]?[.brightness] else { return }
            let raw = Int((value * Double(level.maximum)).rounded())
            levels[key]?[.brightness]?.current = raw
            send(.brightness, raw, to: key)
        case .software:
            softwareLevels[displayID] = value
            PanelBrightness.setSoftware(displayID, value)
        }
    }

    /// Contrast or volume over DDC (or brightness), in percent.
    @discardableResult
    func setLevel(_ displayID: UInt32, _ feature: DDC.Feature, percent: Int) -> Bool {
        if feature == .brightness, display(displayID)?.brightnessMethod != nil {
            setBrightness(displayID, Double(percent) / 100)
            return true
        }
        guard let index = displays.firstIndex(where: { $0.id == displayID }), let level = levels[displays[index].key]?[feature] else { return false }
        let key = displays[index].key
        let raw = Int((Double(percent) / 100 * Double(level.maximum)).rounded())
        levels[key]?[feature]?.current = raw
        if feature == .contrast { displays[index].contrast = percent }
        if feature == .volume { displays[index].volume = percent }
        send(feature, raw, to: key)
        return true
    }

    /// Writes a value, keeping only the newest one while a write is under way (a slider moves faster
    /// than I2C). Some monitors report a contrast or volume but ignore writes to it (a monitor
    /// without speakers): the first write is read back, and a level that did not change is dropped.
    private func send(_ feature: DDC.Feature, _ raw: Int, to key: String) {
        ddcWanted[key, default: [:]][feature] = raw
        let token = DisplayConfiguration.levelToken(key: key, feature: feature)
        guard !ddcSending.contains(token) else { return }
        ddcSending.insert(token)
        Task {
            var last: Int?
            while let value = ddcWanted[key]?[feature] {
                ddcWanted[key]?[feature] = nil
                await ddc.write(feature, value: value, key: key)
                last = value
            }
            ddcSending.remove(token)
            guard feature != .brightness, let last, !ddcVerified.contains(token), let read = await ddc.read(feature, key: key) else { return }
            guard read.current != last, ddcWanted[key]?[feature] == nil else {
                ddcVerified.insert(token)
                return
            }
            levels[key]?[feature] = nil
            store.update { $0.ignoredLevels.insert(token) }
            configuration = store.configuration
            refresh()
        }
    }

    /// Whether a monitor ignored a write to this level (and the level is no longer shown).
    func ignoresLevel(_ displayID: UInt32, _ feature: DDC.Feature) -> Bool {
        guard let key = display(displayID)?.key else { return false }
        return configuration.ignoredLevels.contains(DisplayConfiguration.levelToken(key: key, feature: feature))
    }

    // MARK: Brightness keys

    func setBrightnessKeys(_ on: Bool) {
        store.update { $0.brightnessKeys = on }
        configuration = store.configuration
        updateBrightnessKeys()
    }

    func updateBrightnessKeys() {
        guard running, configuration.brightnessKeys else {
            keys.stop()
            brightnessKeysNeedAccess = false
            return
        }
        brightnessKeysNeedAccess = !keys.start()
    }

    private func displayUnderPointer() -> DisplayInfo? {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }),
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        let id = number.uint32Value
        if let scaled = scalers.first(where: { $0.value.displayID == id }) { return displays.first { $0.key == scaled.key } }
        return display(id)
    }

    private func displayUnderPointerTakesKeys() -> Bool {
        guard let display = displayUnderPointer() else { return false }
        return display.kind == .external && display.brightnessMethod != nil
    }

    private func stepBrightnessUnderPointer(up: Bool) {
        guard let display = displayUnderPointer(), let brightness = display.brightness else { return }
        let next = ((brightness / Self.keyStep).rounded() + (up ? 1 : -1)) * Self.keyStep
        setBrightness(display.id, next)
    }

    // MARK: Virtual displays

    @discardableResult
    func addVirtual(size: DisplaySize, hiDPI: Bool, hertz: Int = 60, name: String? = nil) throws -> VirtualDisplaySpec {
        let base = name?.trimmingCharacters(in: .whitespaces).nilIfEmpty ?? String(localized: "Virtual Display")
        let spec = VirtualDisplaySpec(name: configuration.freeName(base: base),
                                      size: size, hiDPI: hiDPI, refreshRate: hertz, serial: configuration.freeSerial())
        guard plugIn(spec) else {
            let message = String(localized: "macOS did not add the virtual display.")
            error = message
            throw DisplaySystem.Failure.unavailable(message)
        }
        store.update { $0.virtualDisplays.append(spec) }
        configuration = store.configuration
        error = nil
        refreshSoon()
        return spec
    }

    func removeVirtual(_ id: UUID) {
        virtuals[id] = nil
        store.update { $0.virtualDisplays.removeAll { $0.id == id } }
        configuration = store.configuration
        refreshSoon()
    }

    @discardableResult
    private func plugIn(_ spec: VirtualDisplaySpec) -> Bool {
        // The chosen size first, then the common sizes no larger, so its size can be changed like a monitor's.
        let others = VirtualDisplaySpec.presets.filter { $0 != spec.size && $0.width <= spec.size.width && $0.height <= spec.size.height }
        guard let display = VirtualDisplay(name: spec.name, serial: spec.serial, sizes: [spec.size] + others.reversed(), hiDPI: spec.hiDPI,
                                           refreshRate: spec.refreshRate) else { return false }
        virtuals[spec.id] = display
        return true
    }

    /// A display that was just plugged in or out shows up in the list a moment later.
    private func refreshSoon() {
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refresh() }
    }

    // MARK: Scaling

    /// Draws a monitor at `size` through a HiDPI virtual display it mirrors; nil stops.
    func setScale(_ displayID: UInt32, _ size: DisplaySize?) async throws {
        guard let display = display(displayID), display.kind != .virtual else { return }
        endScaling(display.key)
        store.update { $0.scaled.removeAll { $0.displayKey == display.key } }
        if let size {
            let spec = ScaledDisplaySpec(displayKey: display.key, size: size, serial: configuration.freeSerial())
            store.update { $0.scaled.append(spec) }
            configuration = store.configuration
            do {
                try await startScaling(spec)
            } catch {
                store.update { $0.scaled.removeAll { $0.displayKey == display.key } }
                configuration = store.configuration
                self.error = error.localizedDescription
                refresh()
                throw error
            }
        }
        configuration = store.configuration
        error = nil
        refreshSoon()
    }

    /// Stops scaling a monitor, connected or not.
    func forgetScale(_ key: String) {
        endScaling(key)
        store.update { $0.scaled.removeAll { $0.displayKey == key } }
        configuration = store.configuration
        refreshSoon()
    }

    private func startScaling(_ spec: ScaledDisplaySpec) async throws {
        guard running, scalers[spec.displayKey] == nil,
              let monitor = DisplaySystem.onlineIDs().first(where: { DisplaySystem.key(of: $0) == spec.displayKey }) else { return }
        let name = String(localized: "\(names[spec.displayKey] ?? DisplaySystem.name(of: monitor, kind: .external)) (Scaled)")
        let hertz = CGDisplayCopyDisplayMode(monitor).map { Int($0.refreshRate.rounded()) }.flatMap { $0 > 0 ? $0 : nil } ?? 60
        let millimeters = CGDisplayScreenSize(monitor)
        guard let scaler = VirtualDisplay(name: name, serial: spec.serial, sizes: [spec.size], hiDPI: true, refreshRate: hertz,
                                          physicalMillimeters: millimeters.width > 0 ? millimeters : nil) else {
            throw DisplaySystem.Failure.unavailable(String(localized: "macOS did not add the virtual display."))
        }
        scalers[spec.displayKey] = scaler
        // The new display comes online a moment later.
        for _ in 0..<30 where !DisplaySystem.onlineIDs().contains(scaler.displayID) { try? await Task.sleep(for: .milliseconds(100)) }
        let wasMain = CGDisplayIsMain(monitor) != 0
        let origin = CGDisplayBounds(monitor).origin
        do {
            try DisplaySystem.moveOrigin(scaler.displayID, to: origin)
            try DisplaySystem.mirror(monitor, of: scaler.displayID)
            if wasMain { try DisplaySystem.makeMain(scaler.displayID) }
        } catch {
            scalers[spec.displayKey] = nil
            throw error
        }
        refresh()
    }

    private func endScaling(_ key: String) {
        guard let scaler = scalers[key] else { return }
        let wasMain = CGDisplayIsMain(scaler.displayID) != 0
        let monitor = DisplaySystem.onlineIDs().first { DisplaySystem.key(of: $0) == key && $0 != scaler.displayID }
        if let monitor { try? DisplaySystem.mirror(monitor, of: nil) }
        scalers[key] = nil
        if wasMain, let monitor {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { try? DisplaySystem.makeMain(monitor) }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
