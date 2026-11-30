import CryptoKit
import Darwin
import Foundation
import Security

/// Code signing requirements and checks shared by the app, its administrator helper, the command
/// line tool and the updater, so every side asks for the same signature.
public enum CodeSigning {
    /// Signed with a Developer ID certificate Apple issued to `team`. The two certificate fields are
    /// Apple's Developer ID markers: without them an Apple Development or Mac App Store certificate
    /// of the same team would pass too.
    public static func developerID(team: String) -> String {
        "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""
    }

    public static func developerID(identifier: String, team: String) -> String {
        "identifier \"\(identifier)\" and " + developerID(team: team)
    }

    /// The Team ID the running program is signed with; nil for ad hoc and self-signed builds.
    public static var ownTeamID: String? {
        ownInformation()?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// Whether the running program carries the app's own Developer ID team. Released builds do;
    /// development builds (ad hoc or a local certificate) do not, so they neither update themselves
    /// nor install the charge helper.
    public static var isSignedByAppTeam: Bool { ownTeamID == AppIdentity.teamID }

    /// A requirement met by `identifier` signed with the same certificate as the running program, so
    /// a release (Developer ID) and a development build (a local certificate) each recognise their own
    /// app. nil when the running program is ad hoc signed: it has no signer to compare with.
    public static func sameSigner(identifier: String) -> String? {
        guard let certificates = ownInformation()?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certificates.first else { return nil }
        let digest = Insecure.SHA1.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
        return "identifier \"\(identifier)\" and certificate leaf = H\"\(digest)\""
    }

    /// Whether the process at the other end of a connected Unix socket meets `requirement`. Checked
    /// through the peer's audit token, which another process cannot take over the way it could reuse
    /// a process id.
    public static func peer(of socket: Int32, satisfies requirement: String) -> Bool {
        var token = audit_token_t()
        var length = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(socket, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &length) == 0 else { return false }
        let tokenData = withUnsafeBytes(of: &token) { Data($0) }
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: tokenData] as CFDictionary, [], &code) == errSecSuccess,
              let code else { return false }
        var compiled: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, [], &compiled) == errSecSuccess, let compiled else { return false }
        return SecCodeCheckValidity(code, [], compiled) == errSecSuccess
    }

    private static func ownInformation() -> [String: Any]? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess else { return nil }
        return information as? [String: Any]
    }
}
