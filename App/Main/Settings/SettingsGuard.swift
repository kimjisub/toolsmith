import AppKit
import Combine
import ToolsmithKit

/// Tells the user when the settings file was changed outside the app in a way that weakens it: apps
/// removed from those whose copies are never recorded, or captures saved somewhere else. The values
/// the app last saved are kept in the keychain (`GuardedSettings`), which another program cannot
/// write without the user's approval, and compared with the file at launch, before any module starts.
@MainActor enum SettingsGuard {
    /// One record per settings file, so a development build with its own support folder keeps its own.
    private static var item: KeychainItem { KeychainItem(account: "settings-guard " + SettingsStore.defaultURL.path) }

    /// Compares, asks the user if something changed, then keeps the record up to date with every change
    /// the app saves. Nothing is recorded when the keychain could not be read: that would replace the
    /// record the next launch compares with.
    static func watch(_ store: SettingsStore) -> AnyCancellable? {
        let saved: GuardedSettings?
        do {
            saved = try item.read().flatMap { try? JSONDecoder().decode(GuardedSettings.self, from: $0) }
        } catch {
            return nil
        }
        if let saved {
            let changes = saved.changes(in: store.settings)
            if !changes.isEmpty, ask(changes) { store.update { saved.restore(into: &$0) } }
        }
        var recorded = saved
        return store.$settings
            .map(GuardedSettings.init)
            .removeDuplicates()
            .sink { value in
                guard value != recorded, let data = try? JSONEncoder().encode(value), item.save(data) else { return }
                recorded = value
            }
    }

    /// True to put the previous values back.
    private static func ask(_ changes: GuardedSettings.Changes) -> Bool {
        var lines: [String] = []
        if !changes.removedIgnoredApps.isEmpty {
            let names = changes.removedIgnoredApps.map(appName).formatted(.list(type: .and).locale(Locale.app))
            lines.append(String(localized: "Copies from these apps will now be recorded in clipboard history: \(names)."))
        }
        if let folder = changes.captureFolder {
            lines.append(String(localized: "Captures will now be saved to \(folderName(folder.to)) instead of \(folderName(folder.from))."))
        }
        lines.append(String(localized: "If you didn’t make this change, restore the previous settings."))
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Settings were changed outside \(AppIdentity.name)")
        alert.informativeText = lines.joined(separator: "\n\n")
        alert.addButton(withTitle: String(localized: "Restore"))
        alert.addButton(withTitle: String(localized: "Keep Changes"))
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private static func folderName(_ path: String?) -> String {
        guard let path else { return String(localized: "the Desktop") }
        return (path as NSString).abbreviatingWithTildeInPath
    }
}
