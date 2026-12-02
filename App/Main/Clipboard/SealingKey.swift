import CryptoKit
import Foundation
import ToolsmithKit

/// The keys the clipboard history and the snippets are sealed with (`ClipCipher`), kept in this Mac's
/// keychain so another program reading their files needs the user's approval to open them.
enum SealingKey {
    static let clipboard = KeychainItem(account: "clipboard-history-key")
    static let snippets = KeychainItem(account: "snippets-key")
    private static let size = 32

    /// The key, made and saved the first time. nil when the keychain could not be read (locked, or
    /// the user declined) or holds something else: a new key then would make the files unreadable.
    static func load(_ item: KeychainItem) -> SymmetricKey? {
        do {
            if let data = try item.read() { return data.count == size ? SymmetricKey(data: data) : nil }
        } catch {
            return nil
        }
        let key = ClipCipher.newKey()
        return item.save(key.withUnsafeBytes { Data($0) }) ? key : nil
    }
}
