import XCTest
@testable import ToolsmithKit

final class DisplayTests: XCTestCase {
    private func mode(_ id: Int32, _ width: Int, _ height: Int, scale: Int = 1, hz: Double = 60, listed: Bool = true) -> DisplayMode {
        DisplayMode(id: id, width: width, height: height, pixelWidth: width * scale, pixelHeight: height * scale, refreshRate: hz, isListed: listed)
    }

    private lazy var dellModes: [DisplayMode] = [
        mode(1, 3840, 2160, hz: 120), mode(2, 3840, 2160, hz: 60),
        mode(3, 1920, 1080, scale: 2, hz: 120), mode(4, 1920, 1080, scale: 2, hz: 60), mode(5, 1920, 1080, hz: 60),
        mode(6, 2560, 1440, scale: 2, hz: 120), mode(7, 2560, 1440, scale: 2, hz: 60),
        mode(8, 3008, 1692, scale: 2, hz: 120, listed: false), mode(9, 1280, 720, hz: 60, listed: false),
    ]

    // MARK: Modes

    func testResolutionsAreLargestFirstWithHiDPIBeforeLowResolution() {
        let listed = DisplayModeCatalog.resolutions(dellModes)
        XCTAssertEqual(listed.map(\.text), ["3840 x 2160", "2560 x 1440 HiDPI", "1920 x 1080 HiDPI", "1920 x 1080"])
        XCTAssertEqual(listed[0].refreshRates, [120, 60])
        let all = DisplayModeCatalog.resolutions(dellModes, all: true)
        XCTAssertEqual(all.map(\.text), ["3840 x 2160", "3008 x 1692 HiDPI", "2560 x 1440 HiDPI", "1920 x 1080 HiDPI", "1920 x 1080", "1280 x 720"])
        XCTAssertFalse(all[1].isListed)
    }

    func testModeForASizePrefersHiDPIAndKeepsTheCurrentRate() {
        let current = dellModes[0] // 3840 x 2160 at 120
        XCTAssertEqual(DisplayModeCatalog.mode(in: dellModes, size: DisplaySize(width: 1920, height: 1080), current: current)?.id, 3)
        XCTAssertEqual(DisplayModeCatalog.mode(in: dellModes, size: DisplaySize(width: 1920, height: 1080), hiDPI: false, current: current)?.id, 5)
        XCTAssertEqual(DisplayModeCatalog.mode(in: dellModes, size: DisplaySize(width: 2560, height: 1440), hertz: 60)?.id, 7)
        // No current rate at that size: the highest.
        XCTAssertEqual(DisplayModeCatalog.mode(in: dellModes, size: DisplaySize(width: 2560, height: 1440), current: mode(0, 1, 1, hz: 75))?.id, 6)
        XCTAssertNil(DisplayModeCatalog.mode(in: dellModes, size: DisplaySize(width: 1000, height: 1000)))
        XCTAssertNil(DisplayModeCatalog.mode(in: dellModes, size: DisplaySize(width: 1920, height: 1080), hertz: 144))
    }

    func testRefreshRatesAndConfirmation() {
        XCTAssertEqual(DisplayModeCatalog.refreshRates(in: dellModes, like: dellModes[3]), [120, 60])
        XCTAssertEqual(DisplayModeCatalog.mode(in: dellModes, like: dellModes[3], hertz: 120)?.id, 3)
        XCTAssertFalse(DisplayModeCatalog.needsConfirmation(from: dellModes[0], to: dellModes[2]))
        XCTAssertFalse(DisplayModeCatalog.needsConfirmation(from: dellModes[0], to: dellModes[7]), "another size at the same rate")
        XCTAssertTrue(DisplayModeCatalog.needsConfirmation(from: dellModes[0], to: dellModes[1]), "another refresh rate")
        XCTAssertFalse(DisplayModeCatalog.needsConfirmation(from: nil, to: dellModes[1]))
    }

    func testTheShortListHasHiDPISizesAndThePanelsOwn() {
        let listed = DisplayModeCatalog.listing(dellModes).filter(\.isListed).map(\.id)
        // 3840 x 2160 (the panel) and every HiDPI mode; not 1920 x 1080 or 1280 x 720 at low resolution.
        XCTAssertEqual(Set(listed), [1, 2, 3, 4, 6, 7, 8])
        let old = [mode(1, 1280, 1024), mode(2, 1024, 768, listed: false)]
        XCTAssertTrue(DisplayModeCatalog.listing(old).allSatisfy(\.isListed), "no HiDPI: everything")
    }

    func testSizeParsing() {
        XCTAssertEqual(DisplaySize(parsing: "1920x1080"), DisplaySize(width: 1920, height: 1080))
        XCTAssertEqual(DisplaySize(parsing: "2560 X 1440"), DisplaySize(width: 2560, height: 1440))
        XCTAssertNil(DisplaySize(parsing: "1920"))
        XCTAssertNil(DisplaySize(parsing: "0x100"))
        XCTAssertNil(DisplaySize(parsing: "axb"))
    }

    // MARK: DDC

    func testDDCRequestsCarryTheirChecksum() {
        // 0x6E ^ 0x51 ^ 0x82 ^ 0x01 ^ 0x10 = 0xAC
        XCTAssertEqual(DDC.getRequest(.brightness), [0x82, 0x01, 0x10, 0xAC])
        XCTAssertEqual(DDC.setRequest(.brightness, value: 80), [0x84, 0x03, 0x10, 0x00, 0x50, 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ 0x00 ^ 0x50])
        XCTAssertEqual(DDC.setRequest(.volume, value: 300)[3...4], [0x01, 0x2C])
        XCTAssertEqual(DDC.setRequest(.contrast, value: -5)[3...4], [0x00, 0x00])
    }

    func testDDCReplies() {
        // As a Dell answered for brightness: 87 of 100.
        let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x57, 0x97, 0x00]
        let value = DDC.parseReply(reply, for: .brightness)
        XCTAssertEqual(value?.current, 87)
        XCTAssertEqual(value?.maximum, 100)
        XCTAssertNil(DDC.parseReply(reply, for: .contrast), "a reply for another feature")
        var failed = reply
        failed[3] = 0x01
        XCTAssertNil(DDC.parseReply(failed, for: .brightness), "unsupported feature")
        XCTAssertNil(DDC.parseReply([UInt8](repeating: 0, count: 12), for: .brightness))
        XCTAssertNil(DDC.parseReply(Array(reply.prefix(6)), for: .brightness))
    }

    // MARK: Command line

    func testParsingCommands() throws {
        XCTAssertEqual(try DisplayCommand.parse([]), .list)
        XCTAssertEqual(try DisplayCommand.parse(["modes", "main", "--all"]), .modes(.main, all: true))
        XCTAssertEqual(try DisplayCommand.parse(["mode", "3", "2560x1440@60"]), .mode(.id(3), DisplaySize(width: 2560, height: 1440), hiDPI: nil, hertz: 60))
        XCTAssertEqual(try DisplayCommand.parse(["mode", "dell", "1920x1080", "@120Hz", "--lowres"]),
                       .mode(.name("dell"), DisplaySize(width: 1920, height: 1080), hiDPI: false, hertz: 120))
        XCTAssertEqual(try DisplayCommand.parse(["refresh", "builtin", "120"]), .refresh(.builtIn, 120))
        XCTAssertEqual(try DisplayCommand.parse(["rotate", "5", "90"]), .rotate(.id(5), 90))
        XCTAssertEqual(try DisplayCommand.parse(["mirror", "5", "off"]), .mirror(.id(5), of: nil))
        XCTAssertEqual(try DisplayCommand.parse(["mirror", "5", "main"]), .mirror(.id(5), of: .main))
        XCTAssertEqual(try DisplayCommand.parse(["disable", "builtin"]), .enable(.builtIn, false))
        XCTAssertEqual(try DisplayCommand.parse(["brightness", "3", "40%"]), .level(.id(3), .brightness, 40))
        XCTAssertEqual(try DisplayCommand.parse(["virtual", "add", "--name", "Share", "1920x1080", "--hidpi", "--hz", "30"]),
                       .virtualAdd(DisplaySize(width: 1920, height: 1080), hiDPI: true, hertz: 30, name: "Share"))
        XCTAssertEqual(try DisplayCommand.parse(["virtual", "remove", "Share"]), .virtualRemove("Share"))
        XCTAssertEqual(try DisplayCommand.parse(["scale", "3", "off"]), .scale(.id(3), nil))
        XCTAssertEqual(try DisplayCommand.parse(["scale", "3", "3200x1800"]), .scale(.id(3), DisplaySize(width: 3200, height: 1800)))
    }

    func testParsingRefusesWhatItCannotRun() {
        for words in [["rotate", "3", "45"], ["brightness", "3", "101"], ["mode", "3"], ["mode", "3", "big"], ["virtual", "add", "100x100"],
                      ["virtual", "add", "1920x1080", "--hz", "75"], ["list", "extra"], ["teleport"], ["virtual"], ["mode", "3", "1920x1080@fast"]] {
            XCTAssertThrowsError(try DisplayCommand.parse(words), "\(words)")
        }
    }

    func testSelectors() {
        let displays = [
            DisplayInfo(id: 1, key: "a", name: "Color LCD", kind: .builtIn),
            DisplayInfo(id: 3, key: "b", name: "DELL U2725QE", kind: .external, isMain: true),
            DisplayInfo(id: 5, key: "c", name: "DELL U2725QE", kind: .external),
            DisplayInfo(id: 9, key: "d", name: "Sidecar Display", kind: .external, isEnabled: false),
        ]
        XCTAssertEqual(try DisplaySelector("main").resolve(in: displays).get().id, 3)
        XCTAssertEqual(try DisplaySelector("builtin").resolve(in: displays).get().id, 1)
        XCTAssertEqual(try DisplaySelector("5").resolve(in: displays).get().id, 5)
        XCTAssertEqual(try DisplaySelector("lcd").resolve(in: displays).get().id, 1)
        XCTAssertEqual(DisplaySelector("dell").resolve(in: displays), .failure(.several("dell", ["3 DELL U2725QE", "5 DELL U2725QE"])))
        XCTAssertEqual(DisplaySelector("sidecar").resolve(in: displays), .failure(.none("sidecar")), "a display that is off")
        XCTAssertEqual(try DisplaySelector("sidecar").resolve(in: displays, includeOff: true).get().id, 9)
    }

    func testHelpListsTheDisplayCommand() {
        XCTAssertTrue(CLIHelp.usage.contains("display"))
        XCTAssertEqual(CLIHelp.answer(CLIRequest(arguments: ["display", "--help"]))?.output, DisplayCommand.usage)
        XCTAssertNil(CLIHelp.answer(CLIRequest(arguments: ["display", "list"])))
    }

    func testReport() {
        var display = DisplayInfo(id: 3, key: "b", name: "DELL U2725QE", kind: .external, isMain: true, originX: 0, originY: 0,
                                  mode: mode(3, 1920, 1080, scale: 2, hz: 120), brightness: 0.87, brightnessMethod: .ddc, contrast: 75, volume: 50)
        display.rotation = 90
        let text = DisplayReport([display]).text
        XCTAssertEqual(text, """
        3  DELL U2725QE  [external, main]
          1920x1080 HiDPI (3840x2160 pixels) at 120 Hz, rotated 90, at 0,0
          brightness 87% (ddc), contrast 75%, volume 50%
        """)
        let modes = DisplayReport.modesText(DisplayInfo(id: 3, key: "b", name: "DELL", kind: .external, mode: dellModes[0], modes: dellModes), all: false)
        XCTAssertTrue(modes.hasPrefix("3  DELL\n* 3840 x 2160  120/60 Hz"))
    }

    // MARK: Configuration

    func testVirtualDisplayNamesAndSerials() {
        var configuration = DisplayConfiguration()
        XCTAssertEqual(configuration.freeName(base: "Virtual Display"), "Virtual Display")
        XCTAssertEqual(configuration.freeSerial(), 1)
        configuration.virtualDisplays = [VirtualDisplaySpec(name: "Virtual Display", size: DisplaySize(width: 1920, height: 1080), hiDPI: true, serial: 1)]
        configuration.scaled = [ScaledDisplaySpec(displayKey: "x", size: DisplaySize(width: 3200, height: 1800), serial: 2)]
        XCTAssertEqual(configuration.freeName(base: "Virtual Display"), "Virtual Display 2")
        XCTAssertEqual(configuration.freeSerial(), 3)
        XCTAssertEqual(configuration.virtualDisplays[0].pixelSize, DisplaySize(width: 3840, height: 2160))
    }

    func testScaleChoicesKeepThePanelsShape() {
        let choices = ScaledDisplaySpec.choices(native: DisplaySize(width: 3840, height: 2160))
        XCTAssertEqual(choices.first, DisplaySize(width: 3840, height: 2160))
        XCTAssertEqual(choices.last, DisplaySize(width: 1920, height: 1080))
        XCTAssertTrue(choices.contains(DisplaySize(width: 2560, height: 1440)))
        XCTAssertTrue(choices.allSatisfy { $0.width % 2 == 0 && $0.height % 2 == 0 })
        XCTAssertEqual(ScaledDisplaySpec.nativeSize(of: dellModes), DisplaySize(width: 3840, height: 2160))
    }

    func testConfigurationRoundTripsAndReadsAnEmptyFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("display.json")
        let store = DisplayConfigStore(fileURL: url)
        store.update { $0.brightnessKeys = true; $0.virtualDisplays.append(VirtualDisplaySpec(name: "V", size: DisplaySize(width: 1280, height: 720), hiDPI: false, serial: 1)) }
        let reopened = DisplayConfigStore(fileURL: url)
        XCTAssertEqual(reopened.configuration, store.configuration)
        let empty = try JSONDecoder().decode(DisplayConfiguration.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, DisplayConfiguration())
    }
}
