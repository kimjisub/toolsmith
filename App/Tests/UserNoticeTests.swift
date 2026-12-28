import XCTest
@testable import ToolsmithKit

final class UserNoticeTests: XCTestCase {
    func testALongerLineStaysLonger() throws {
        let short = try XCTUnwrap(UserNotice("Copied.", tone: .done).seconds)
        let long = try XCTUnwrap(UserNotice(String(repeating: "word ", count: 12), tone: .done).seconds)
        XCTAssertLessThan(short, long)
        XCTAssertLessThan(short, try XCTUnwrap(UserNotice("Copied.", tone: .problem).seconds), "a problem stays longer than a success")
        XCTAssertLessThanOrEqual(try XCTUnwrap(UserNotice(String(repeating: "word ", count: 200), tone: .problem).seconds), 9)
    }

    func testWorkUnderWayStaysUntilReplaced() { XCTAssertNil(UserNotice("Converting…", tone: .working).seconds) }
}
