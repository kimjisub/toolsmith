import AppKit
import CoreGraphics
import ToolsmithKit

/// The Mac's displays as CoreGraphics reports and changes them. Sizes, refresh rates, the main
/// display and mirroring use public calls. Turning the picture and switching a display off have no
/// public call: they go through `PrivateDisplayCalls`, and when macOS drops those calls only those
/// two controls stop working.
@MainActor enum DisplaySystem {
    /// The vendor id written into the module's virtual displays ("ts"), to tell them apart.
    static let virtualVendor: UInt32 = 0x7473

    enum Failure: LocalizedError {
        case noMode
        case system(CGError)
        case unavailable(String)

        var errorDescription: String? {
            switch self {
            case .noMode: return String(localized: "The display does not offer that size.")
            case .system(let error): return String(localized: "macOS did not make the change (error \(error.rawValue)).")
            case .unavailable(let what): return what
            }
        }
    }

    // MARK: Reading

    static func onlineIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static func key(of id: CGDirectDisplayID) -> String {
        DisplayInfo.key(vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id), serial: CGDisplaySerialNumber(id))
    }

    /// What CoreGraphics knows of one display. Brightness, DDC levels and whether it can be turned
    /// (slow to ask: `PrivateDisplayCalls.canRotate`) are filled in by the controller.
    static func info(_ id: CGDirectDisplayID, virtualNames: [UInt32: String] = [:]) -> DisplayInfo {
        let bounds = CGDisplayBounds(id)
        let mirror = CGDisplayMirrorsDisplay(id)
        let isVirtual = CGDisplayVendorNumber(id) == virtualVendor
        let kind: DisplayKind = CGDisplayIsBuiltin(id) != 0 ? .builtIn : isVirtual ? .virtual : .external
        return DisplayInfo(id: id, key: key(of: id), name: virtualNames[id] ?? name(of: id, kind: kind), kind: kind,
                           isMain: CGDisplayIsMain(id) != 0, isEnabled: true, originX: Int(bounds.origin.x), originY: Int(bounds.origin.y),
                           rotation: Int(CGDisplayRotation(id).rounded()),
                           mode: CGDisplayCopyDisplayMode(id).map { mode($0, listed: true) }, modes: modes(of: id),
                           mirrorOf: mirror == kCGNullDirectDisplay ? nil : mirror)
    }

    /// The name macOS shows for the display (System Settings, the menu bar's display menu).
    static func name(of id: CGDirectDisplayID, kind: DisplayKind) -> String {
        screenName(of: id) ?? (kind == .builtIn ? String(localized: "Built-in Display") : String(localized: "Display \(id)"))
    }

    /// nil for a display that is not a screen of its own (one that mirrors another).
    static func screenName(of id: CGDirectDisplayID) -> String? {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }?.localizedName
    }

    /// Every mode, HiDPI and low resolution alike, marked for the short list.
    static func modes(of id: CGDirectDisplayID) -> [DisplayMode] {
        DisplayModeCatalog.listing(cgModes(id).filter { $0.isUsableForDesktopGUI() }.map { mode($0, listed: true) })
    }

    /// With the low-resolution copies of HiDPI sizes, which CoreGraphics leaves out unless asked.
    static func cgModes(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
    }

    private static func mode(_ mode: CGDisplayMode, listed: Bool) -> DisplayMode {
        DisplayMode(id: mode.ioDisplayModeID, width: mode.width, height: mode.height, pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight,
                    refreshRate: mode.refreshRate, isListed: listed)
    }

    // MARK: Changing

    /// One configuration transaction. `.permanently` survives a restart, as System Settings does;
    /// switching a display off is for this session only.
    private static func configure(_ option: CGConfigureOption = .permanently, _ body: (CGDisplayConfigRef?) throws -> CGError) throws {
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success else { throw Failure.system(begin) }
        let result: CGError
        do { result = try body(config) } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
        guard result == .success else {
            CGCancelDisplayConfiguration(config)
            throw Failure.system(result)
        }
        let complete = CGCompleteDisplayConfiguration(config, option)
        guard complete == .success else { throw Failure.system(complete) }
    }

    static func setMode(_ id: CGDirectDisplayID, modeID: Int32) throws {
        guard let mode = cgModes(id).first(where: { $0.ioDisplayModeID == modeID }) else { throw Failure.noMode }
        try configure { CGConfigureDisplayWithDisplayMode($0, id, mode, nil) }
    }

    /// Moves the display to the origin, and every other display with it, so it becomes the main one.
    static func makeMain(_ id: CGDirectDisplayID) throws {
        let target = CGDisplayBounds(id).origin
        guard target != .zero else { return }
        try configure { config in
            for other in onlineIDs() where CGDisplayMirrorsDisplay(other) == kCGNullDirectDisplay {
                let origin = CGDisplayBounds(other).origin
                let error = CGConfigureDisplayOrigin(config, other, Int32(origin.x - target.x), Int32(origin.y - target.y))
                if error != .success { return error }
            }
            return .success
        }
    }

    /// Shows `master`'s picture on `id`; nil stops.
    static func mirror(_ id: CGDirectDisplayID, of master: CGDirectDisplayID?) throws {
        try configure { CGConfigureDisplayMirrorOfDisplay($0, id, master ?? kCGNullDirectDisplay) }
    }

    /// Moves one display to a point of the arrangement (a scaled monitor's virtual display takes the monitor's place).
    static func moveOrigin(_ id: CGDirectDisplayID, to point: CGPoint) throws {
        try configure { CGConfigureDisplayOrigin($0, id, Int32(point.x), Int32(point.y)) }
    }

    static func setEnabled(_ id: CGDirectDisplayID, _ on: Bool) throws {
        guard let enable = PrivateDisplayCalls.configureEnabled else {
            throw Failure.unavailable(String(localized: "This version of macOS does not let apps switch a display off."))
        }
        try configure(.forSession) { enable($0, id, on) }
    }

    static func rotate(_ id: CGDirectDisplayID, degrees: Int) throws {
        guard PrivateDisplayCalls.rotate(id, degrees: degrees) else {
            throw Failure.unavailable(String(localized: "This display cannot be turned."))
        }
    }
}

/// The two display calls macOS keeps private: System Settings uses MonitorPanel to turn the
/// picture, and SkyLight to switch a display off. Both are looked up at run time; nil or false when
/// the system no longer has them.
enum PrivateDisplayCalls {
    typealias ConfigureEnabled = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

    static let configureEnabled: ConfigureEnabled? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(handle, "SLSConfigureDisplayEnabled") else { return nil }
        return unsafeBitCast(symbol, to: ConfigureEnabled.self)
    }()

    private typealias DisplayWithID = @convention(c) (AnyObject, Selector, Int32) -> AnyObject?
    private typealias SetOrientation = @convention(c) (AnyObject, Selector, Int32) -> Void

    /// MonitorPanel's display list (MPDisplayMgr). Making one takes about a third of a second and it
    /// knows the displays of that moment, so it is kept and made again only for a display it does not know.
    @MainActor private static var manager: NSObject?
    @MainActor private static var managerLoaded = false

    @MainActor private static func display(_ id: CGDirectDisplayID) -> NSObject? {
        if !managerLoaded {
            managerLoaded = true
            dlopen("/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel", RTLD_LAZY)
        }
        if let known = lookUp(id) { return known }
        manager = (NSClassFromString("MPDisplayMgr") as? NSObject.Type)?.init()
        return lookUp(id)
    }

    @MainActor private static func lookUp(_ id: CGDirectDisplayID) -> NSObject? {
        let selector = NSSelectorFromString("displayWithID:")
        guard let manager, manager.responds(to: selector), let method = manager.method(for: selector) else { return nil }
        return unsafeBitCast(method, to: DisplayWithID.self)(manager, selector, Int32(bitPattern: id)) as? NSObject
    }

    @MainActor static func canRotate(_ id: CGDirectDisplayID) -> Bool {
        guard let display = display(id), display.responds(to: NSSelectorFromString("canChangeOrientation")) else { return false }
        return (display.value(forKey: "canChangeOrientation") as? Bool) ?? false
    }

    @MainActor static func rotate(_ id: CGDirectDisplayID, degrees: Int) -> Bool {
        let selector = NSSelectorFromString("setOrientation:")
        guard canRotate(id), let display = display(id), let method = display.method(for: selector) else { return false }
        unsafeBitCast(method, to: SetOrientation.self)(display, selector, Int32(degrees))
        return true
    }
}
