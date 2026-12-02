import Foundation

/// Which display a command means: its id from `toolsmith display`, "main", "builtin", or part of its name.
public enum DisplaySelector: Equatable, Sendable {
    case id(UInt32)
    case main
    case builtIn
    case name(String)

    public init(_ word: String) {
        switch word.lowercased() {
        case "main": self = .main
        case "builtin", "built-in", "internal": self = .builtIn
        default: self = UInt32(word).map(DisplaySelector.id) ?? .name(word)
        }
    }

    public enum Failure: Error, Equatable {
        case none(String)
        case several(String, [String])
    }

    /// The one display meant, among the ones that are on unless `includeOff`.
    public func resolve(in displays: [DisplayInfo], includeOff: Bool = false) -> Result<DisplayInfo, Failure> {
        let pool = includeOff ? displays : displays.filter(\.isEnabled)
        let matches: [DisplayInfo]
        switch self {
        case .id(let id): matches = pool.filter { $0.id == id }
        case .main: matches = pool.filter(\.isMain)
        case .builtIn: matches = pool.filter { $0.kind == .builtIn }
        case .name(let text):
            let exact = pool.filter { $0.name.caseInsensitiveCompare(text) == .orderedSame }
            matches = exact.isEmpty ? pool.filter { $0.name.localizedCaseInsensitiveContains(text) } : exact
        }
        switch matches.count {
        case 1: return .success(matches[0])
        case 0: return .failure(.none(description))
        default: return .failure(.several(description, matches.map { "\($0.id) \($0.name)" }))
        }
    }

    public var description: String {
        switch self {
        case .id(let id): return "\(id)"
        case .main: return "main"
        case .builtIn: return "builtin"
        case .name(let text): return text
        }
    }

    public static func message(_ failure: Failure) -> String {
        switch failure {
        case .none(let what): return "No display matches \"\(what)\". Run: toolsmith display list"
        case .several(let what, let names): return "\"\(what)\" matches more than one display; use its id:\n" + names.map { "  \($0)" }.joined(separator: "\n")
        }
    }
}

/// `toolsmith display …`: parsing is pure; the app runs the commands through the same controller the
/// screen uses.
public enum DisplayCommand: Equatable, Sendable {
    case list
    case modes(DisplaySelector, all: Bool)
    /// hiDPI nil: HiDPI when the size has it.
    case mode(DisplaySelector, DisplaySize, hiDPI: Bool?, hertz: Int?)
    case refresh(DisplaySelector, Int)
    case rotate(DisplaySelector, Int)
    case main(DisplaySelector)
    /// nil target: stop mirroring.
    case mirror(DisplaySelector, of: DisplaySelector?)
    case enable(DisplaySelector, Bool)
    case level(DisplaySelector, DDC.Feature, Int)
    case virtualList
    case virtualAdd(DisplaySize, hiDPI: Bool, hertz: Int, name: String?)
    case virtualRemove(String)
    /// nil size: stop scaling.
    case scale(DisplaySelector, DisplaySize?)

    public static let usage = """
    Usage: toolsmith display <command> [--json]

      list                               Every display: id, name, size, refresh rate, rotation, brightness
      modes <display> [--all]            The sizes a display offers (--all: also the ones System Settings hides)
      mode <display> <W>x<H> [@<Hz>] [--hidpi|--lowres]
                                         Set the size (HiDPI when the size has it, unless --lowres)
      refresh <display> <Hz>             Set the refresh rate at the current size
      rotate <display> <0|90|180|270>    Turn the picture
      main <display>                     Make it the main display (the menu bar and the Dock)
      mirror <display> <other>|off       Show the other display's picture on it, or stop
      enable <display> / disable <display>
                                         Switch a display off while it stays plugged in, or on again
                                         (until you log out; the last display stays on)
      brightness <display> <0-100>       The built-in display, a monitor over DDC, or by darkening the picture
      contrast <display> <0-100>         Over DDC
      volume <display> <0-100>           The monitor's speakers, over DDC
      virtual list                       The virtual displays this app makes
      virtual add <W>x<H> [--hidpi] [--hz <30|60|120>] [--name <name>]
                                         Add a virtual display (it stays until removed, while the app runs)
      virtual remove <id|name>           Remove one
      scale <display> <W>x<H>|off        Draw the display at any size (through a HiDPI virtual display), or stop

    <display> is an id from "toolsmith display list", main, builtin or part of a name.
    """

    public enum ParseError: Error, Equatable {
        case usage(String)
    }

    public static func parse(_ words: [String]) throws -> DisplayCommand {
        guard let verb = words.first?.lowercased() else { return .list }
        var rest = Array(words.dropFirst())
        func take(_ what: String) throws -> String {
            guard !rest.isEmpty else { throw ParseError.usage("\(verb) needs \(what)") }
            return rest.removeFirst()
        }
        func flag(_ name: String) -> Bool {
            guard let index = rest.firstIndex(where: { $0.lowercased() == name }) else { return false }
            rest.remove(at: index)
            return true
        }
        func option(_ name: String) throws -> String? {
            guard let index = rest.firstIndex(where: { $0.lowercased() == name }) else { return nil }
            guard index + 1 < rest.count else { throw ParseError.usage("\(name) needs a value") }
            let value = rest[index + 1]
            rest.removeSubrange(index...index + 1)
            return value
        }
        func done(_ command: DisplayCommand) throws -> DisplayCommand {
            guard rest.isEmpty else { throw ParseError.usage("\(verb): unexpected \(rest.joined(separator: " "))") }
            return command
        }
        func percent() throws -> Int {
            let text = try take("a value from 0 to 100").trimmingCharacters(in: CharacterSet(charactersIn: "%"))
            guard let value = Int(text), (0...100).contains(value) else { throw ParseError.usage("\(verb) takes 0-100") }
            return value
        }
        func size(_ text: String) throws -> DisplaySize {
            guard let size = DisplaySize(parsing: text) else { throw ParseError.usage("\(verb) takes a size like 1920x1080") }
            return size
        }

        switch verb {
        case "list", "status":
            return try done(.list)
        case "modes":
            let all = flag("--all")
            return try done(.modes(DisplaySelector(try take("a display")), all: all))
        case "mode":
            let hiDPI: Bool? = flag("--hidpi") ? true : flag("--lowres") ? false : nil
            let display = DisplaySelector(try take("a display"))
            var text = try take("a size like 1920x1080")
            var hertz: Int?
            if let at = text.firstIndex(of: "@") {
                hertz = Int(text[text.index(after: at)...].lowercased().replacingOccurrences(of: "hz", with: ""))
                guard hertz != nil else { throw ParseError.usage("mode takes a refresh rate like @60") }
                text = String(text[..<at])
            } else if let next = rest.first, next.hasPrefix("@") {
                rest.removeFirst()
                hertz = Int(next.dropFirst().lowercased().replacingOccurrences(of: "hz", with: ""))
                guard hertz != nil else { throw ParseError.usage("mode takes a refresh rate like @60") }
            }
            return try done(.mode(display, try size(text), hiDPI: hiDPI, hertz: hertz))
        case "refresh":
            let display = DisplaySelector(try take("a display"))
            guard let hertz = Int(try take("a refresh rate").lowercased().replacingOccurrences(of: "hz", with: "")), hertz > 0 else {
                throw ParseError.usage("refresh takes a rate in Hz, like 60")
            }
            return try done(.refresh(display, hertz))
        case "rotate":
            let display = DisplaySelector(try take("a display"))
            guard let degrees = Int(try take("0, 90, 180 or 270")), DisplayInfo.rotations.contains(degrees) else {
                throw ParseError.usage("rotate takes 0, 90, 180 or 270")
            }
            return try done(.rotate(display, degrees))
        case "main":
            return try done(.main(DisplaySelector(try take("a display"))))
        case "mirror":
            let display = DisplaySelector(try take("a display"))
            let other = try take("another display or off")
            return try done(.mirror(display, of: other.lowercased() == "off" ? nil : DisplaySelector(other)))
        case "enable", "disable":
            return try done(.enable(DisplaySelector(try take("a display")), verb == "enable"))
        case "brightness", "contrast", "volume":
            let feature: DDC.Feature = verb == "brightness" ? .brightness : verb == "contrast" ? .contrast : .volume
            let display = DisplaySelector(try take("a display"))
            return try done(.level(display, feature, try percent()))
        case "virtual":
            switch try take("list, add or remove").lowercased() {
            case "list":
                return try done(.virtualList)
            case "add":
                let hiDPI = flag("--hidpi")
                let name = try option("--name")
                let hertzText = try option("--hz")
                let hertz = hertzText.flatMap(Int.init) ?? 60
                guard VirtualDisplaySpec.refreshRates.contains(hertz) else { throw ParseError.usage("--hz takes 30, 60 or 120") }
                let size = try size(try take("a size like 1920x1080"))
                guard VirtualDisplaySpec.widthRange.contains(size.width), VirtualDisplaySpec.heightRange.contains(size.height) else {
                    let (w, h) = (VirtualDisplaySpec.widthRange, VirtualDisplaySpec.heightRange)
                    throw ParseError.usage("virtual add takes a width of \(w.lowerBound)-\(w.upperBound) and a height of \(h.lowerBound)-\(h.upperBound)")
                }
                return try done(.virtualAdd(size, hiDPI: hiDPI, hertz: hertz, name: name))
            case "remove":
                return try done(.virtualRemove(try take("an id or a name")))
            default:
                throw ParseError.usage("virtual takes list, add or remove")
            }
        case "scale":
            let display = DisplaySelector(try take("a display"))
            let text = try take("a size like 2560x1440, or off")
            return try done(.scale(display, text.lowercased() == "off" ? nil : try size(text)))
        default:
            throw ParseError.usage("Unknown display command: \(verb)")
        }
    }
}

/// What `toolsmith display` prints: one block per display, or the JSON form of the same.
public struct DisplayReport: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var id: UInt32
        public var name: String
        public var kind: String
        public var main: Bool
        public var enabled: Bool
        public var size: String?
        public var hiDPI: Bool?
        public var pixels: String?
        public var refreshRate: Int?
        public var rotation: Int
        public var origin: String
        public var mirrorOf: UInt32?
        public var brightness: Int?
        public var brightnessMethod: String?
        public var contrast: Int?
        public var volume: Int?
        public var scaledTo: String?
        public var virtualID: String?
    }

    public var displays: [Entry]

    public init(_ displays: [DisplayInfo]) {
        self.displays = displays.map { display in
            Entry(id: display.id, name: display.name, kind: display.kind.rawValue, main: display.isMain, enabled: display.isEnabled,
                  size: display.mode.map { $0.size.text }, hiDPI: display.mode?.isHiDPI,
                  pixels: display.mode.map { "\($0.pixelWidth)x\($0.pixelHeight)" }, refreshRate: display.mode?.hertz,
                  rotation: display.rotation, origin: "\(display.originX),\(display.originY)", mirrorOf: display.mirrorOf,
                  brightness: display.brightness.map { Int(($0 * 100).rounded()) }, brightnessMethod: display.brightnessMethod?.rawValue,
                  contrast: display.contrast, volume: display.volume, scaledTo: display.scaledTo?.text, virtualID: display.virtualID?.uuidString)
        }
    }

    public var text: String {
        guard !displays.isEmpty else { return "No displays." }
        return displays.map { entry in
            var head = "\(entry.id)  \(entry.name)  [\(entry.kind)\(entry.main ? ", main" : "")\(entry.enabled ? "" : ", off")]"
            if let virtualID = entry.virtualID { head += "  virtual \(virtualID.prefix(8).lowercased())" }
            var lines = [head]
            if let size = entry.size {
                var line = "  \(size)\(entry.hiDPI == true ? " HiDPI" : "")"
                if let pixels = entry.pixels { line += " (\(pixels) pixels)" }
                if let rate = entry.refreshRate, rate > 0 { line += " at \(rate) Hz" }
                if entry.rotation != 0 { line += ", rotated \(entry.rotation)" }
                line += ", at \(entry.origin)"
                lines.append(line)
            }
            if let mirror = entry.mirrorOf { lines.append("  mirrors \(mirror)") }
            if let scaled = entry.scaledTo { lines.append("  scaled to \(scaled)") }
            var levels: [String] = []
            if let brightness = entry.brightness { levels.append("brightness \(brightness)%" + (entry.brightnessMethod.map { " (\($0))" } ?? "")) }
            if let contrast = entry.contrast { levels.append("contrast \(contrast)%") }
            if let volume = entry.volume { levels.append("volume \(volume)%") }
            if !levels.isEmpty { lines.append("  " + levels.joined(separator: ", ")) }
            return lines.joined(separator: "\n")
        }
        .joined(separator: "\n")
    }

    /// The sizes of one display, the current one marked.
    public static func modesText(_ display: DisplayInfo, all: Bool) -> String {
        let resolutions = DisplayModeCatalog.resolutions(display.modes, all: all)
        guard !resolutions.isEmpty else { return "\(display.name) reports no modes." }
        let current = display.mode
        return (["\(display.id)  \(display.name)"] + resolutions.map { resolution in
            let isCurrent = current.map { $0.size == resolution.size && $0.isHiDPI == resolution.isHiDPI } ?? false
            let rates = resolution.refreshRates.filter { $0 > 0 }.map { "\($0)" }.joined(separator: "/")
            return "\(isCurrent ? "*" : " ") \(resolution.text)" + (rates.isEmpty ? "" : "  \(rates) Hz") + (resolution.isListed ? "" : "  (hidden)")
        })
        .joined(separator: "\n")
    }
}
