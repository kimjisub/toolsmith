import Foundation

/// A display the module makes up: macOS treats it as a monitor that is plugged in for as long as the
/// module runs (for screen sharing, recording at a set size, or a Mac without a monitor).
public struct VirtualDisplaySpec: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// In points.
    public var size: DisplaySize
    public var hiDPI: Bool
    public var refreshRate: Int
    /// The serial number macOS knows it by, so it keeps its place in the arrangement across launches.
    public var serial: UInt32

    public init(id: UUID = UUID(), name: String, size: DisplaySize, hiDPI: Bool, refreshRate: Int = 60, serial: UInt32) {
        self.id = id
        self.name = name
        self.size = size
        self.hiDPI = hiDPI
        self.refreshRate = refreshRate
        self.serial = serial
    }

    public var pixelSize: DisplaySize { hiDPI ? DisplaySize(width: size.width * 2, height: size.height * 2) : size }

    /// Sizes offered when adding one.
    public static let presets: [DisplaySize] = [
        DisplaySize(width: 1280, height: 720), DisplaySize(width: 1440, height: 900), DisplaySize(width: 1920, height: 1080),
        DisplaySize(width: 1920, height: 1200), DisplaySize(width: 2560, height: 1440), DisplaySize(width: 2560, height: 1600),
        DisplaySize(width: 3840, height: 2160),
    ]
    public static let widthRange = 640...7680
    public static let heightRange = 480...4320
    public static let refreshRates = [30, 60, 120]
}

/// A monitor drawn at a size of the user's choosing: the module makes a HiDPI virtual display of
/// that size and shows it on the monitor, which macOS then scales to fit.
public struct ScaledDisplaySpec: Codable, Equatable, Sendable {
    /// The monitor (`DisplayInfo.key`).
    public var displayKey: String
    public var size: DisplaySize
    public var serial: UInt32

    public init(displayKey: String, size: DisplaySize, serial: UInt32) {
        self.displayKey = displayKey
        self.size = size
        self.serial = serial
    }

    /// Sizes to offer for a monitor whose panel has `native` pixels: from the panel's own size down
    /// to half of it, keeping its shape, on even numbers.
    public static func choices(native: DisplaySize) -> [DisplaySize] {
        let factors: [Double] = [1.0, 1.1, 1.2, 1.25, 1.33, 1.4, 1.5, 1.6, 1.75, 2.0]
        var seen = Set<DisplaySize>()
        return factors.compactMap { factor in
            let width = Int((Double(native.width) / factor / 2).rounded()) * 2
            let height = Int((Double(native.height) / factor / 2).rounded()) * 2
            let size = DisplaySize(width: width, height: height)
            return seen.insert(size).inserted ? size : nil
        }
    }

    /// The panel's own pixels: the largest mode that is not HiDPI, else the largest pixel size.
    public static func nativeSize(of modes: [DisplayMode]) -> DisplaySize? {
        modes.filter { !$0.isHiDPI }.map(\.size).max()
            ?? modes.map { DisplaySize(width: $0.pixelWidth, height: $0.pixelHeight) }.max()
    }
}

/// What the module keeps: its virtual displays, the monitors it scales and whether the brightness
/// keys reach external monitors.
public struct DisplayConfiguration: Codable, Equatable, Sendable {
    public var virtualDisplays: [VirtualDisplaySpec]
    public var scaled: [ScaledDisplaySpec]
    public var brightnessKeys: Bool
    /// Monitor levels that are reported over DDC but ignore writes ("<monitor key>#<feature code>").
    public var ignoredLevels: Set<String>

    public init(virtualDisplays: [VirtualDisplaySpec] = [], scaled: [ScaledDisplaySpec] = [], brightnessKeys: Bool = false,
                ignoredLevels: Set<String> = []) {
        self.virtualDisplays = virtualDisplays
        self.scaled = scaled
        self.brightnessKeys = brightnessKeys
        self.ignoredLevels = ignoredLevels
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        virtualDisplays = try container.decodeIfPresent([VirtualDisplaySpec].self, forKey: .virtualDisplays) ?? []
        scaled = try container.decodeIfPresent([ScaledDisplaySpec].self, forKey: .scaled) ?? []
        brightnessKeys = try container.decodeIfPresent(Bool.self, forKey: .brightnessKeys) ?? false
        ignoredLevels = try container.decodeIfPresent(Set<String>.self, forKey: .ignoredLevels) ?? []
    }

    public static func levelToken(key: String, feature: DDC.Feature) -> String { "\(key)#\(feature.rawValue)" }

    /// A serial number no display of the module uses yet.
    public func freeSerial() -> UInt32 {
        let used = Set(virtualDisplays.map(\.serial) + scaled.map(\.serial))
        var serial: UInt32 = 1
        while used.contains(serial) { serial += 1 }
        return serial
    }

    /// A name for a new virtual display: "Virtual Display", then "Virtual Display 2" and so on.
    public func freeName(base: String) -> String {
        let names = Set(virtualDisplays.map(\.name))
        guard names.contains(base) else { return base }
        var number = 2
        while names.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }
}

/// The module's file (`display/display.json` in the support folder).
public final class DisplayConfigStore {
    public private(set) var configuration = DisplayConfiguration()
    private var document: JSONDocument<DisplayConfiguration>

    public init(fileURL: URL) {
        document = JSONDocument(fileURL: fileURL)
        if let loaded = document.load() { configuration = loaded }
    }

    public func update(_ change: (inout DisplayConfiguration) -> Void) {
        var next = configuration
        change(&next)
        guard next != configuration else { return }
        configuration = next
        document.save(configuration)
    }
}
