import Foundation
import ToolsmithKit

/// Where the OpenRouter key lives: this Mac's keychain, under the app's own service name (its bundle id).
enum KeyStore {
    private static let item = KeychainItem(account: "openrouter-api-key")

    static var savedKey: String? {
        guard let data = try? item.read(), let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    /// The key to use, if there is one. Only the keychain holds it: a key built into the app would be
    /// readable by anyone with a copy. Reading it may make macOS ask the user to allow it (when the
    /// item was saved by a differently signed build), so this is only called at the moment of asking the AI.
    static var key: String? { savedKey }

    /// Whether a key is saved in the keychain, without reading it.
    static var hasSavedKey: Bool { item.exists }

    /// Whether there is a key to use, without reading it.
    static var isAvailable: Bool { hasSavedKey }

    @discardableResult static func save(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return item.save(Data(trimmed.utf8))
    }

    static func delete() {
        item.delete()
    }
}
