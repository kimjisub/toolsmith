import Foundation
import Security

/// A generic password in this Mac's login keychain under the app's service name. The app that saved
/// it reads it silently; any other program makes macOS ask the user first.
public struct KeychainItem: Sendable {
    public struct ReadError: Error, Equatable {
        public let status: OSStatus
    }

    private let service: String
    private let account: String

    public init(account: String, service: String = AppIdentity.bundleID) {
        self.service = service
        self.account = account
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// The saved bytes, or nil when there is no such item. Throws when the keychain could not be read
    /// (locked, or the user declined), which must not be taken for "no item".
    public func read() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw ReadError(status: status) }
        return data
    }

    /// Whether the item exists, without reading it. Asking for its attributes alone never raises the
    /// keychain's permission dialog, so this is safe to call while drawing.
    public var exists: Bool {
        var request = query
        request[kSecReturnAttributes as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        return SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess
    }

    @discardableResult public func save(_ data: Data) -> Bool {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    public func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
