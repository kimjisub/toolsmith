import Foundation
import XCTest
@testable import ToolsmithKit

final class SingleInstanceTests: XCTestCase {
    func testOnlyOneHoldsTheLockUntilItLetsGo() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("lock")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var first = SingleInstance(lockFile: file)
        XCTAssertNotNil(first)
        XCTAssertNil(SingleInstance(lockFile: file))
        first = nil
        XCTAssertNotNil(SingleInstance(lockFile: file))
    }

    func testWaitsForTheOneOnItsWayOut() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("lock")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var first = SingleInstance(lockFile: file)
        XCTAssertNotNil(first)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { first = nil }
        XCTAssertNotNil(SingleInstance(lockFile: file, patience: 5))
    }

    func testAnUnusableLockFileDoesNotKeepTheAppFromStarting() {
        XCTAssertNotNil(SingleInstance(lockFile: URL(fileURLWithPath: "/dev/null/lock")))
    }
}
