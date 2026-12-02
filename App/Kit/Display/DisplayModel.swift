import Foundation

/// One way a display can be driven: its size in points, the pixels behind them and the refresh rate.
/// A mode with more pixels than points is HiDPI (sharp text at that size).
public struct DisplayMode: Codable, Hashable, Sendable {
    /// The system's id for the mode on that display.
    public var id: Int32
    public var width: Int
    public var height: Int
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var refreshRate: Double
    /// In the list the system's own settings show. The others come only with "show all".
    public var isListed: Bool

    public init(id: Int32, width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, refreshRate: Double, isListed: Bool = true) {
        self.id = id
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
        self.isListed = isListed
    }

    public var isHiDPI: Bool { pixelWidth > width }
    /// Whole hertz; 0 for a display that does not report one.
    public var hertz: Int { Int(refreshRate.rounded()) }
    public var size: DisplaySize { DisplaySize(width: width, height: height) }

    /// "1920 x 1080", with "HiDPI" when it is.
    public var sizeText: String { "\(width) x \(height)" + (isHiDPI ? " HiDPI" : "") }
    public var refreshText: String { hertz > 0 ? "\(hertz) Hz" : "-" }
}

/// A size in points.
public struct DisplaySize: Codable, Hashable, Sendable, Comparable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public static func < (a: DisplaySize, b: DisplaySize) -> Bool { (a.width, a.height) < (b.width, b.height) }

    /// "1920x1080" or "1920 x 1080"; nil for anything else or a side under 1.
    public init?(parsing text: String) {
        let parts = text.lowercased().replacingOccurrences(of: " ", with: "").split(separator: "x")
        guard parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]), width > 0, height > 0 else { return nil }
        self.init(width: width, height: height)
    }

    public var text: String { "\(width)x\(height)" }
}

public enum DisplayKind: String, Codable, Sendable {
    case builtIn, external, virtual
}

/// How a display's brightness is set: the panel itself (built-in), the monitor over DDC, or by
/// darkening the picture (gamma) when the monitor does not listen.
public enum BrightnessMethod: String, Codable, Sendable {
    case builtIn, ddc, software
}

/// A display as the module shows it. Displays that are switched off are kept with `isEnabled` false
/// so they can be switched on again.
public struct DisplayInfo: Codable, Identifiable, Equatable, Sendable {
    /// The system's display id (changes across reconnections; good for this session).
    public var id: UInt32
    /// Stays the same for the same monitor: vendor, model and serial number.
    public var key: String
    public var name: String
    public var kind: DisplayKind
    public var isMain: Bool
    public var isEnabled: Bool
    public var originX: Int
    public var originY: Int
    /// Degrees: 0, 90, 180 or 270.
    public var rotation: Int
    public var canRotate: Bool
    public var mode: DisplayMode?
    public var modes: [DisplayMode]
    /// The display this one shows the picture of.
    public var mirrorOf: UInt32?
    /// 0...1; nil when it cannot be read.
    public var brightness: Double?
    public var brightnessMethod: BrightnessMethod?
    /// 0...100 over DDC; nil when the monitor does not answer.
    public var contrast: Int?
    public var volume: Int?
    /// The size the picture is drawn at when the module scales it through a virtual display.
    public var scaledTo: DisplaySize?
    /// A virtual display made by the module: its id in the configuration.
    public var virtualID: UUID?

    public init(id: UInt32, key: String, name: String, kind: DisplayKind, isMain: Bool = false, isEnabled: Bool = true,
                originX: Int = 0, originY: Int = 0, rotation: Int = 0, canRotate: Bool = false, mode: DisplayMode? = nil,
                modes: [DisplayMode] = [], mirrorOf: UInt32? = nil, brightness: Double? = nil, brightnessMethod: BrightnessMethod? = nil,
                contrast: Int? = nil, volume: Int? = nil, scaledTo: DisplaySize? = nil, virtualID: UUID? = nil) {
        self.id = id
        self.key = key
        self.name = name
        self.kind = kind
        self.isMain = isMain
        self.isEnabled = isEnabled
        self.originX = originX
        self.originY = originY
        self.rotation = rotation
        self.canRotate = canRotate
        self.mode = mode
        self.modes = modes
        self.mirrorOf = mirrorOf
        self.brightness = brightness
        self.brightnessMethod = brightnessMethod
        self.contrast = contrast
        self.volume = volume
        self.scaledTo = scaledTo
        self.virtualID = virtualID
    }

    /// The key a monitor is remembered by: vendor, model and serial number as the system reports them.
    public static func key(vendor: UInt32, model: UInt32, serial: UInt32) -> String { "\(vendor)-\(model)-\(serial)" }

    public static let rotations = [0, 90, 180, 270]
}
