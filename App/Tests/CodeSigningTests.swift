import Darwin
import Security
import XCTest
@testable import ToolsmithKit

final class CodeSigningTests: XCTestCase {
    /// The test runner's own signing identifier, or nil when it is ad hoc signed.
    private func ownIdentifier() -> String? {
        var code: SecCode?, staticCode: SecStaticCode?, information: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess
        else { return nil }
        return (information as? [String: Any])?[kSecCodeInfoIdentifier as String] as? String
    }

    func testDeveloperIDRequirementCompiles() {
        var compiled: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(CodeSigning.developerID(identifier: "a.b", team: "ABCDE12345") as CFString, [], &compiled), errSecSuccess)
    }

    /// Both ends of a socket pair are this process: it must meet a requirement naming its own
    /// identifier (and signer, when it has one) and fail one naming another app.
    func testPeerIsCheckedByItsSignature() throws {
        let identifier = try XCTUnwrap(ownIdentifier())
        var pair: [Int32] = [0, 0]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
        defer { close(pair[0]); close(pair[1]) }
        XCTAssertTrue(CodeSigning.peer(of: pair[0], satisfies: "identifier \"\(identifier)\""))
        XCTAssertFalse(CodeSigning.peer(of: pair[0], satisfies: "identifier \"com.example.impostor\""))
        XCTAssertFalse(CodeSigning.peer(of: -1, satisfies: "identifier \"\(identifier)\""))
        guard let requirement = CodeSigning.sameSigner(identifier: identifier) else { return }
        XCTAssertTrue(CodeSigning.peer(of: pair[0], satisfies: requirement))
        XCTAssertFalse(CodeSigning.peer(of: pair[0], satisfies: try XCTUnwrap(CodeSigning.sameSigner(identifier: "com.example.impostor"))))
    }
}
