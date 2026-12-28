import Foundation
import XCTest
@testable import ToolsmithKit

final class SwitchesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testAnAwakeSessionEndsAtItsTimeAndWithTheMacsRun() {
        let hour = AwakeSession(.hour, from: now, boot: "a")
        XCTAssertTrue(hour.isActive(at: now.addingTimeInterval(3599), boot: "a"))
        XCTAssertFalse(hour.isActive(at: now.addingTimeInterval(3600), boot: "a"))
        XCTAssertFalse(hour.isActive(at: now, boot: "b"), "the Mac restarted")
        let forever = AwakeSession(.forever, from: now, boot: "a")
        XCTAssertNil(forever.until)
        XCTAssertTrue(forever.isActive(at: now.addingTimeInterval(1e7), boot: "a"))
    }

    func testAwakeSettingsSurviveTheFileAndAnOlderFileHasNone() throws {
        var settings = Settings()
        settings.awakeDuration = .twoHours; settings.awakeKeepsDisplay = false
        settings.awakeSession = AwakeSession(.twoHours, from: now, boot: "a")
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings)), settings)
        let old = try JSONDecoder().decode(Settings.self, from: Data(#"{"schemaVersion":2}"#.utf8))
        XCTAssertEqual(old.awakeDuration, .forever); XCTAssertTrue(old.awakeKeepsDisplay); XCTAssertNil(old.awakeSession)
    }

    func testDurationLabels() {
        XCTAssertEqual(AwakeDuration.forever.label(locale: Locale(identifier: "ko")), "끌 때까지")
        XCTAssertEqual(AwakeDuration.hour.label(locale: Locale(identifier: "ko")), "1시간")
    }

    func testHoldingFinishesAndRepeatsDoNotStartOver() {
        var hold = HoldToFinish()
        XCTAssertEqual(hold.progress(at: now), 0)
        hold.press(at: now); hold.press(at: now.addingTimeInterval(1))
        XCTAssertEqual(hold.progress(at: now.addingTimeInterval(1)), 0.5, accuracy: 0.001)
        XCTAssertEqual(hold.progress(at: now.addingTimeInterval(5)), 1)
        hold.release()
        XCTAssertEqual(hold.progress(at: now.addingTimeInterval(5)), 0)
    }

    func testEnergyModesThisMacOffers() {
        let all = EnergyMode.choices(capabilities: "Capabilities for AC Power:\n displaysleep\n lowpowermode\n highpowermode\n")
        XCTAssertEqual(all, [.automatic, .low, .high])
        let two = EnergyMode.choices(capabilities: " sleep\n lowpowermode\n")
        XCTAssertEqual(two, [.automatic, .low])
        XCTAssertEqual(EnergyMode.choices(capabilities: " sleep\n"), [])
        XCTAssertEqual(EnergyMode.high.pmsetArguments(onAdapter: true, choices: all), ["-c", "powermode", "2"])
        XCTAssertEqual(EnergyMode.low.pmsetArguments(onAdapter: false, choices: two), ["-b", "lowpowermode", "1"])
        XCTAssertNil(EnergyMode.high.pmsetArguments(onAdapter: true, choices: two))
    }
}
