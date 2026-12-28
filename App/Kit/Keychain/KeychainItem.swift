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

    #if TOOLSMITH_DEV
    /// A development build started with `TOOLSMITH_SUPPORT_DIR` keeps its secrets in that folder. In the
    /// keychain they would be the released app's items, and macOS would ask the user about every one
    /// of them each time a newly built (newly signed) copy starts.
    private var file: URL? {
        guard let folder = ProcessInfo.processInfo.environment["TOOLSMITH_SUPPORT_DIR"], !folder.isEmpty else { return nil }
        let name = String(account.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }.suffix(120))
        return URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("keychain", isDirectory: true).appendingPathComponent(name)
    }
    #endif

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// The saved bytes, or nil when there is no such item. Throws when the keychain could not be read
    /// (locked, or the user declined), which must not be taken for "no item".
    public func read() throws -> Data? {
        #if TOOLSMITH_DEV
        if let file { return try? Data(contentsOf: file) }
        #endif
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
        #if TOOLSMITH_DEV
        if let file { return FileManager.default.fileExists(atPath: file.path) }
        #endif
        var request = query
        request[kSecReturnAttributes as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        return SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess
    }

    @discardableResult public func save(_ data: Data) -> Bool {
        #if TOOLSMITH_DEV
        if let file {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            return FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
        }
        #endif
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    public func delete() {
        #if TOOLSMITH_DEV
        if let file {
            try? FileManager.default.removeItem(at: file)
            return
        }
        #endif
        SecItemDelete(query as CFDictionary)
    }
}
