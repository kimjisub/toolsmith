#if TOOLSMITH_DEV
import AppKit

/// The display module's development aids, run from the command line of a development build.
extension DisplayModule {
    func runDevelopmentAid(_ arguments: [String]) {
        // `--press-brightness-key up|down [seconds]`: after a while (6 s), press a brightness key as the
        // keyboard sends it, from inside the app (macOS drops events posted by a process without Accessibility).
        if let index = arguments.firstIndex(of: "--press-brightness-key"), index + 1 < arguments.count {
            let up = arguments[index + 1] == "up"
            let delay = index + 2 < arguments.count ? Double(arguments[index + 2]) ?? 6 : 6
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Self.pressBrightnessKey(up: up) }
        }
    }

    static func pressBrightnessKey(up: Bool) {
        let code = up ? 2 : 3
        for flags in [0x0A, 0x0B] {
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags) << 8),
                               timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: (code << 16) | (flags << 8), data2: -1)?
                .cgEvent?.post(tap: .cgSessionEventTap)
        }
        NSLog("pressed brightness %@", up ? "up" : "down")
    }
}
#endif
