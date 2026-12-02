import AppKit
import CoreGraphics

/// The keyboard's brightness keys for external monitors: while the pointer is on a monitor (not the
/// built-in display), a brightness key changes that monitor and macOS does not see it. On the
/// built-in display the keys work as always. Needs Accessibility (an event tap that changes events).
@MainActor final class BrightnessKeys {
    /// Whether the pointer is on a display whose brightness the module sets.
    var takesKeys: () -> Bool = { false }
    /// One step up or down on that display.
    var step: (_ up: Bool) -> Void = { _ in }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    /// False when Accessibility is not granted.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard AXIsProcessTrusted() else { return false }
        // NX_SYSDEFINED (14): media and brightness keys.
        let mask = CGEventMask(1) << 14
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                           callback: { _, type, event, info in
                                               guard let info else { return Unmanaged.passUnretained(event) }
                                               let keys = Unmanaged<BrightnessKeys>.fromOpaque(info).takeUnretainedValue()
                                               return MainActor.assumeIsolated { keys.filter(type, event) }
                                           }, userInfo: pointer) else { return false }
        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func filter(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        // An auxiliary key: subtype 8, the key code in the high half of data1, down when its flags byte is 0x0A.
        guard type.rawValue == 14, let system = NSEvent(cgEvent: event), system.subtype.rawValue == 8 else { return Unmanaged.passUnretained(event) }
        let code = (system.data1 & 0xFFFF_0000) >> 16
        let down = (system.data1 & 0xFF00) >> 8 == 0x0A
        // NX_KEYTYPE_BRIGHTNESS_UP 2, NX_KEYTYPE_BRIGHTNESS_DOWN 3.
        guard code == 2 || code == 3, takesKeys() else { return Unmanaged.passUnretained(event) }
        if down { step(code == 2) }
        return nil
    }
}
