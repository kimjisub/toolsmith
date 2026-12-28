import AppKit
import Combine
import SwiftUI
import ToolsmithKit

/// Blacks out every display and swallows the keyboard, so the screen and the keys can be wiped.
/// Holding esc ends it; so do five minutes, the display going to sleep and another user's session,
/// so nobody is ever locked out. The keys macOS handles itself (⌘Tab, volume, brightness) are held
/// back with an event tap, which needs Accessibility; without it only ordinary keys are.
@MainActor final class ScreenCleaner: ObservableObject {
    static let longest: Double = 300

    @Published private(set) var progress: Double = 0
    @Published private(set) var isActive = false
    /// Every key is held back, not only the ordinary ones.
    @Published private(set) var locksAllKeys = false

    private var windows: [NSWindow] = []
    private var hold = HoldToFinish()
    private var ticker: Timer?
    private var limit: Timer?
    private var subscriptions: Set<AnyCancellable> = []
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var previousApp: NSRunningApplication?

    func start() {
        guard !isActive else { return }
        locksAllKeys = startTap()
        isActive = true
        previousApp = NSWorkspace.shared.frontmostApplication
        NSApp.activate()
        cover()
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching, .disableHideApplication]
        NSCursor.hide()
        let limit = Timer(timeInterval: Self.longest, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
        RunLoop.main.add(limit, forMode: .common)
        self.limit = limit
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.cover() } }.store(in: &subscriptions)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.screensDidSleepNotification).merge(with: workspace.publisher(for: NSWorkspace.sessionDidResignActiveNotification))
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }.store(in: &subscriptions)
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        limit?.invalidate()
        limit = nil
        subscriptions = []
        NSCursor.unhide()
        NSApp.presentationOptions = []
        windows.forEach { $0.orderOut(nil) }
        windows = []
        previousApp?.activate()
        previousApp = nil
        // esc may still be down: the app behind must not get its repeats. The tap goes when it is let go.
        if progress >= 1, tap != nil {
            ticker?.invalidate()
            ticker = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.isActive == false { self?.endKeys() } }
        } else {
            endKeys()
        }
    }

    private func endKeys() {
        ticker?.invalidate()
        ticker = nil
        hold.release()
        progress = 0
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    /// One black window on every display, again whenever the displays change.
    private func cover() {
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.map { screen in
            let window = CleaningWindow(screen: screen) { [weak self] down in self?.escape(down) }
            window.contentView = NSHostingView(rootView: ScreenCleaningView(cleaner: self).environment(\.locale, .app))
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            return window
        }
        windows.first?.makeKey()
    }

    // MARK: Keys

    /// esc went down (or repeats) or up.
    func escape(_ down: Bool) {
        guard down else {
            guard isActive else { return endKeys() }
            hold.release()
            ticker?.invalidate()
            ticker = nil
            progress = 0
            return
        }
        guard isActive else { return }
        hold.press(at: Date())
        guard ticker == nil else { return }
        let ticker = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
    }

    private func tick() {
        guard isActive else { return }
        progress = hold.progress(at: Date())
        if progress >= 1 { stop() }
    }

    private func startTap() -> Bool {
        endKeys()
        guard AccessibilityPermission.isGranted else { return false }
        // Keys, modifiers and NX_SYSDEFINED (14: volume, brightness and media keys).
        let mask = [CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue, CGEventType.flagsChanged.rawValue, 14].reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1 }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                           callback: { _, type, event, info in
                                               guard let info else { return Unmanaged.passUnretained(event) }
                                               let cleaner = Unmanaged<ScreenCleaner>.fromOpaque(info).takeUnretainedValue()
                                               return MainActor.assumeIsolated { cleaner.swallows(type, event) } ? nil : Unmanaged.passUnretained(event)
                                           }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    /// Whether an event stops here. esc is followed on the way.
    func swallows(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let isEscape = (type == .keyDown || type == .keyUp) && event.getIntegerValueField(.keyboardEventKeycode) == 53
        guard isActive else {
            // Only the esc that ended it is still held back, until it is let go.
            guard isEscape else { return false }
            if type == .keyUp { DispatchQueue.main.async { [weak self] in self?.escape(false) } }
            return true
        }
        if isEscape { escape(type == .keyDown) }
        return true
    }
}

/// A black window over one display that takes the clicks, and the keys the event tap does not.
private final class CleaningWindow: NSPanel {
    private let onEscape: (Bool) -> Void

    init(screen: NSScreen, onEscape: @escaping (Bool) -> Void) {
        self.onEscape = onEscape
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .black
        isOpaque = true
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { true }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown, .keyUp:
            if event.keyCode == 53 { onEscape(event.type == .keyDown) }
        case .flagsChanged: break
        default: super.sendEvent(event)
        }
    }
}

/// What the black screen says: how to end it, dim enough that smudges still show.
struct ScreenCleaningView: View {
    @ObservedObject var cleaner: ScreenCleaner

    var body: some View {
        VStack(spacing: Space.m) {
            Text("Hold esc for 2 seconds to finish").font(.role(.heading)).foregroundStyle(cleaner.progress > 0 ? Ink.primary : Ink.tertiary)
            Text(cleaner.locksAllKeys ? "The keyboard is locked. It unlocks by itself after 5 minutes."
                 : "Volume, brightness and shortcuts like ⌘Tab still work. Allow Accessibility to lock them too.")
                .font(.role(.secondary)).foregroundStyle(Ink.disabled)
            Capsule().fill(Fill.control).frame(width: 160, height: 4)
                .overlay(alignment: .leading) { Capsule().fill(Brand.lavender).frame(width: 160 * cleaner.progress) }
                .opacity(cleaner.progress > 0 ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
    }
}
