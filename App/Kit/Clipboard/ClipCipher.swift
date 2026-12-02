import CryptoKit
import Foundation

/// Seals what the clipboard history and the snippets keep on disk, so another program of the same
/// user reading the files gets nothing it can use, and cannot slip in an entry the user would later paste.
///
/// One key (the app keeps it in the keychain) gives two, separate for each `purpose`: one encrypts and authenticates each value
/// (AES-GCM), the other names content (HMAC) so the same copy is found again without a plain hash on
/// disk, which would give away short copies such as one-time codes by guessing.
public struct ClipCipher: Sendable {
    public enum Failure: Error { case seal }

    private let sealing: SymmetricKey
    private let naming: SymmetricKey

    public init(key: SymmetricKey, purpose: String = "clipboard") {
        sealing = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("\(purpose).seal".utf8), outputByteCount: 32)
        naming = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("\(purpose).name".utf8), outputByteCount: 32)
    }

    public static func newKey() -> SymmetricKey { SymmetricKey(size: .bits256) }

    /// `field` is bound into the sealed value, so a value moved to another column does not open.
    public func seal(_ data: Data, field: String) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: sealing, authenticating: Data(field.utf8)).combined else { throw Failure.seal }
        return combined
    }

    public func open(_ data: Data, field: String) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: sealing, authenticating: Data(field.utf8))
    }

    /// A name for `data` that is the same for the same content and says nothing about it without the key.
    public func name(_ data: Data) -> String {
        HMAC<SHA256>.authenticationCode(for: data, using: naming).map { String(format: "%02x", $0) }.joined()
    }
}
