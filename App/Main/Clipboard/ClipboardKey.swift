import CryptoKit
import Foundation
import ToolsmithKit

/// The key the clipboard history is sealed with (`ClipCipher`), kept in this Mac's keychain so
/// another program reading the history's files needs the user's approval to open them.
enum ClipboardKey {
    private static let item = KeychainItem(account: "clipboard-history-key")
    private static let size = 32

    /// The key, made and saved the first time. nil when the keychain could not be read (locked, or
    /// the user declined) or holds something else: a new key then would make the history unreadable.
    static func load() -> SymmetricKey? {
        do {
            if let data = try item.read() { return data.count == size ? SymmetricKey(data: data) : nil }
        } catch {
            return nil
        }
        let key = ClipCipher.newKey()
        return item.save(key.withUnsafeBytes { Data($0) }) ? key : nil
    }
}
