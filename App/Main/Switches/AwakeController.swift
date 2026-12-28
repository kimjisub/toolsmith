import Combine
import Foundation
import IOKit.pwr_mgt
import ToolsmithKit

/// Keeps the Mac from falling asleep by itself, with a power assertion like `caffeinate`'s. macOS
/// drops the assertion when the app is gone; the session is in the settings, so it goes on when the
/// app reopens (after an update, say) until its time is up or the Mac restarts.
@MainActor final class AwakeController: ObservableObject {
    /// The session going on now.
    @Published private(set) var session: AwakeSession?
    /// Its time was up.
    var onExpired: () -> Void = {}

    private let settings: SettingsStore
    private var assertion: IOPMAssertionID?
    private var timer: Timer?

    init(settings: SettingsStore) { self.settings = settings }

    var isOn: Bool { session != nil }

    /// Picks up the saved session, if it still holds.
    func start() {
        guard session == nil, let saved = settings.settings.awakeSession else { return }
        if saved.isActive(at: Date(), boot: Self.boot) { begin(saved) } else { settings.update { $0.awakeSession = nil } }
    }

    /// Lets go of the Mac without ending the saved session (the module stops, or the app quits).
    func stop() {
        release()
        session = nil
    }

    func turnOn(_ duration: AwakeDuration) { begin(AwakeSession(duration, from: Date(), boot: Self.boot)) }

    func turnOff() {
        stop()
        settings.update { $0.awakeSession = nil }
    }

    func setKeepsDisplay(_ on: Bool) {
        settings.update { $0.awakeKeepsDisplay = on }
        if let session { begin(session) }
    }

    private func begin(_ next: AwakeSession) {
        release()
        let type = settings.settings.awakeKeepsDisplay ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep
        var id = IOPMAssertionID(0)
        guard IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "\(AppIdentity.name): Keep Awake" as CFString, &id) == kIOReturnSuccess else {
            session = nil
            return
        }
        assertion = id
        session = next
        settings.update { $0.awakeSession = next }
        guard let until = next.until else { return }
        let timer = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.turnOff()
                self?.onExpired()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func release() {
        timer?.invalidate()
        timer = nil
        if let assertion { IOPMAssertionRelease(assertion) }
        assertion = nil
    }

    /// Identifies the time since the Mac was started.
    private static let boot: String = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var value = [CChar](repeating: 0, count: size)
        return sysctlbyname("kern.bootsessionuuid", &value, &size, nil, 0) == 0 ? String(cString: value) : ""
    }()
}
