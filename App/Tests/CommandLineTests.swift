import XCTest
@testable import ToolsmithKit

final class CommandLineTests: XCTestCase {
    func testRequestsSplitOffJSON() {
        let request = CLIRequest(arguments: ["charge", "status", "--json"])
        XCTAssertTrue(request.wantsJSON)
        XCTAssertEqual(request.words, ["charge", "status"])
        XCTAssertFalse(CLIRequest(arguments: ["status"]).wantsJSON)
    }

    func testResponsesRoundTrip() throws {
        let response = CLIResponse.usage("nope")
        XCTAssertEqual(response.exitCode, 2)
        XCTAssertEqual(try JSONDecoder().decode(CLIResponse.self, from: JSONEncoder().encode(response)), response)
        XCTAssertTrue(CLIResponse.json(["a": 1]).output.contains("\"a\" : 1"))
    }

    func testHelpAndUnknownCommandsNeedNoApp() throws {
        for arguments in [[], ["help"], ["--help"], ["-h"], ["--json"]] {
            let answer = try XCTUnwrap(CLIHelp.answer(CLIRequest(arguments: arguments)), "\(arguments)")
            XCTAssertEqual(answer, CLIResponse(output: CLIHelp.usage), "\(arguments)")
        }
        XCTAssertTrue(CLIHelp.usage.contains("toolsmith charge --help"))
        XCTAssertEqual(CLIHelp.answer(CLIRequest(arguments: ["charge", "--help"])), CLIResponse(output: ChargeCommand.usage))
        XCTAssertEqual(CLIHelp.answer(CLIRequest(arguments: ["charge", "help", "--json"])), CLIResponse(output: ChargeCommand.usage))

        let unknown = try XCTUnwrap(CLIHelp.answer(CLIRequest(arguments: ["fly"])))
        XCTAssertEqual(unknown.exitCode, 2)
        XCTAssertTrue(unknown.output.hasPrefix("Unknown command: fly\n\nUsage: toolsmith"))

        // These reach the app.
        for arguments in [["status"], ["status", "--json"], ["charge"], ["charge", "limit", "80"]] {
            XCTAssertNil(CLIHelp.answer(CLIRequest(arguments: arguments)), "\(arguments)")
        }
    }

    func testChargeCommandsParse() throws {
        XCTAssertEqual(try ChargeCommand.parse([]), .status)
        XCTAssertEqual(try ChargeCommand.parse(["status"]), .status)
        XCTAssertEqual(try ChargeCommand.parse(["limit", "80"]), .limit(80))
        XCTAssertEqual(try ChargeCommand.parse(["limit", "80%"]), .limit(80))
        XCTAssertEqual(try ChargeCommand.parse(["limit", "100"]), .limit(nil))
        XCTAssertEqual(try ChargeCommand.parse(["limit", "OFF"]), .limit(nil))
        XCTAssertEqual(try ChargeCommand.parse(["sailing", "10"]), .sailing(10))
        XCTAssertEqual(try ChargeCommand.parse(["discharge", "on"]), .discharge(true))
        XCTAssertEqual(try ChargeCommand.parse(["topup", "off"]), .topUp(false))
        XCTAssertEqual(try ChargeCommand.parse(["helper", "status"]), .helperStatus)
        XCTAssertEqual(try ChargeCommand.parse(["helper", "install"]), .helperInstall(wait: false))
        XCTAssertEqual(try ChargeCommand.parse(["helper", "install", "--wait"]), .helperInstall(wait: true))
        XCTAssertEqual(try ChargeCommand.parse(["helper", "uninstall"]), .helperUninstall)
    }

    func testBadChargeCommandsSayWhy() {
        for words in [["limit", "30"], ["limit"], ["limit", "80", "90"], ["sailing", "7"], ["discharge", "yes"], ["helper"], ["helper", "remove"], ["fly"], ["status", "now"]] {
            XCTAssertThrowsError(try ChargeCommand.parse(words), "\(words)") { error in
                guard case ChargeCommand.ParseError.usage(let reason) = error else { return XCTFail("\(error)") }
                XCTAssertFalse(reason.isEmpty)
            }
        }
    }

    func testTheReportReadsForPeopleAndScripts() throws {
        let report = ChargeReport(activity: "holding", summary: "Sailing at 78%", level: 78, onAdapter: true, limit: 80, sailing: 5,
                                  helper: "running", method: "nativeLimit", systemLimit: 78, conflicts: ["AlDente"])
        XCTAssertEqual(report.text, """
        state: Sailing at 78%
        battery: 78%, adapter connected
        limit: 80%
        sailing: 5 points
        helper: running
        method: nativeLimit
        macOS limit: 78%
        other charge apps: AlDente (nothing is changed while they run)
        """)
        XCTAssertEqual(try JSONDecoder().decode(ChargeReport.self, from: JSONEncoder().encode(report)), report)
        XCTAssertEqual(ChargeReport(helper: "notInstalled").text, "helper: notInstalled")
    }

    func testALimitUnderTheLevelSaysHowToComeDown() throws {
        let full = ChargeAbilities(canHold: true, canDischarge: true)
        func held(_ level: Double, limit: Int?, activity: ChargeActivity = .holding, onAdapter: Bool = true,
                  abilities: ChargeAbilities = full, conflicts: [String] = []) -> ChargeSnapshot {
            ChargeSnapshot(activity: activity, level: level, onAdapter: onAdapter, limit: limit, abilities: abilities, conflicts: conflicts)
        }

        // Above the limit, plugged in, not discharging: held there, so say how to bring it down.
        let hint = try XCTUnwrap(ChargeCommand.limitHint(held(80, limit: 50)))
        XCTAssertEqual(hint, "Battery is at 80%, above the limit of 50%: it is held there, not run down. To bring it down to 50%, run: toolsmith charge discharge on")

        // At or below the limit: nothing to bring down.
        XCTAssertNil(ChargeCommand.limitHint(held(50, limit: 50)))
        XCTAssertNil(ChargeCommand.limitHint(held(42, limit: 50)))
        XCTAssertNil(ChargeCommand.limitHint(held(76, limit: 80, activity: .charging)))
        // Already discharging.
        XCTAssertNil(ChargeCommand.limitHint(held(80, limit: 50, activity: .discharging)))
        // No limit (off or 100).
        XCTAssertNil(ChargeCommand.limitHint(held(80, limit: nil, activity: .charging)))
        XCTAssertNil(ChargeCommand.limitHint(held(80, limit: nil)))
        // Unplugged, no way to discharge here, another charge app, or no state at all.
        XCTAssertNil(ChargeCommand.limitHint(held(80, limit: 50, activity: .onBattery, onAdapter: false)))
        XCTAssertNil(ChargeCommand.limitHint(held(80, limit: 50, abilities: ChargeAbilities(canHold: true, canDischarge: false))))
        XCTAssertNil(ChargeCommand.limitHint(held(80, limit: 50, conflicts: ["AlDente"])))
        XCTAssertNil(ChargeCommand.limitHint(nil))

        // The report prints it last and puts it in the JSON only when there is one.
        let report = ChargeReport(helper: "running", hint: hint)
        XCTAssertEqual(report.text, "helper: running\nhint: \(hint)")
        XCTAssertTrue(CLIResponse.json(report).output.contains("\"hint\" : "))
        XCTAssertFalse(CLIResponse.json(ChargeReport(helper: "running")).output.contains("hint"))
        XCTAssertEqual(try JSONDecoder().decode(ChargeReport.self, from: Data(#"{"helper":"running","conflicts":[]}"#.utf8)),
                       ChargeReport(helper: "running"))
    }

    func testPowerdsLimitIsReadFromPmset() {
        let held = """
        Battery level limits:
        (
                {
                Terminated = 0;
                chargeSocLimitDrain = 1;
                chargeSocLimitSoc = 97;
            }
        )
        """
        XCTAssertEqual(NativeChargeLimit.enforced(pmset: held), 97)
        XCTAssertEqual(NativeChargeLimit.enforced(pmset: "Battery level limits:\n(\n)\n"), 100)
    }
}
