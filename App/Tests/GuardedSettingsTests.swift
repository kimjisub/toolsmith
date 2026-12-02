import XCTest
@testable import ToolsmithKit

final class GuardedSettingsTests: XCTestCase {
    private func settings(ignored: [String], folder: String?) -> Settings {
        var settings = Settings()
        settings.clipIgnoredApps = ignored
        settings.captureFolder = folder
        return settings
    }

    func testNothingChanged() {
        let saved = GuardedSettings(settings(ignored: ["a", "b"], folder: "/x"))
        XCTAssertTrue(saved.changes(in: settings(ignored: ["b", "a"], folder: "/x")).isEmpty)
    }
    func testAddedAppsAreNotReported() {
        let saved = GuardedSettings(settings(ignored: ["a"], folder: nil))
        XCTAssertTrue(saved.changes(in: settings(ignored: ["a", "c"], folder: nil)).isEmpty)
    }
    func testRemovedAppsAreReported() {
        let saved = GuardedSettings(settings(ignored: ["a", "b", "c"], folder: nil))
        XCTAssertEqual(saved.changes(in: settings(ignored: ["b"], folder: nil)).removedIgnoredApps, ["a", "c"])
    }
    func testFolderChangeIsReported() {
        let saved = GuardedSettings(settings(ignored: [], folder: nil))
        XCTAssertEqual(saved.changes(in: settings(ignored: [], folder: "/tmp/x")).captureFolder, GuardedSettings.FolderChange(from: nil, to: "/tmp/x"))
        XCTAssertEqual(GuardedSettings(settings(ignored: [], folder: "/a")).changes(in: settings(ignored: [], folder: nil)).captureFolder,
                       GuardedSettings.FolderChange(from: "/a", to: nil))
    }
    func testEmptyFolderIsTheDesktop() {
        let saved = GuardedSettings(settings(ignored: [], folder: nil))
        XCTAssertTrue(saved.changes(in: settings(ignored: [], folder: "")).isEmpty)
    }
    func testRestorePutsBackRemovedAndKeepsAdded() {
        let saved = GuardedSettings(settings(ignored: ["a", "b"], folder: "/x"))
        var current = settings(ignored: ["b", "c"], folder: "/evil")
        saved.restore(into: &current)
        XCTAssertEqual(current.clipIgnoredApps, ["b", "c", "a"]); XCTAssertEqual(current.captureFolder, "/x")
        XCTAssertTrue(saved.changes(in: current).isEmpty)
    }
    func testRoundTrip() throws {
        let saved = GuardedSettings(settings(ignored: ["a"], folder: "/x"))
        XCTAssertEqual(try JSONDecoder().decode(GuardedSettings.self, from: JSONEncoder().encode(saved)), saved)
    }
}
