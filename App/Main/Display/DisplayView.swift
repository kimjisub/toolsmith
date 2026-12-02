import SwiftUI
import ToolsmithKit

enum DisplayStyle {
    static let width: CGFloat = 380
    static let listMaxHeight: CGFloat = 640
    static let levelLabelWidth: CGFloat = 64
    static let percentWidth: CGFloat = 36

    static func symbol(_ display: DisplayInfo) -> String {
        switch display.kind {
        case .builtIn: return "laptopcomputer"
        case .external: return "display"
        case .virtual: return "rectangle.dashed"
        }
    }
}

/// The menu bar panel's display screen: one block per display with its brightness and its size,
/// refresh rate, turning and arrangement, then a way to add a virtual display.
struct DisplayPanelScreen: View {
    @ObservedObject var controller: DisplayController
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let error = controller.error {
                Notice(text: error, action: (String(localized: "Dismiss"), { controller.clearError() }))
            }
            if let pending = controller.pending, let display = controller.display(pending.displayID) {
                Notice(text: String(localized: "Keep this size on \(display.name)? It goes back in \(pending.secondsLeft) s."), tone: .info,
                       action: (String(localized: "Keep"), { controller.keep() }))
            }
            ScrollView {
                VStack(spacing: Space.s) {
                    if controller.displays.isEmpty {
                        EmptyState(symbol: "display", title: String(localized: "No Displays"))
                    }
                    ForEach(controller.displays) { display in DisplayBlock(controller: controller, display: display) }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .scrollIndicators(.never)
            .frame(height: min(max(listHeight, 1), DisplayStyle.listMaxHeight))
            HStack {
                AddVirtualDisplayMenu(controller: controller)
                Spacer()
            }
        }
        .padding(Space.m)
        .frame(width: DisplayStyle.width)
        .foregroundStyle(Ink.primary)
    }
}

/// One display: its name and switch, its levels, then its size and arrangement menus.
private struct DisplayBlock: View {
    @ObservedObject var controller: DisplayController
    let display: DisplayInfo

    var body: some View {
        Panel(padding: Space.m) {
            header
            if display.isEnabled {
                levels
                arrangement
            }
        }
    }

    private var header: some View {
        HStack(spacing: Space.s) {
            Image(systemName: DisplayStyle.symbol(display)).font(.role(.body, weight: .medium)).foregroundStyle(Ink.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(display.name).font(.role(.body, weight: .semibold)).lineLimit(1)
                Text(summary).font(.role(.detail).monospacedDigit()).foregroundStyle(Ink.tertiary).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            if display.isMain { Badge(text: String(localized: "Main"), color: Brand.accent) }
            RowSwitch(title: String(localized: "On"), isOn: Binding(get: { display.isEnabled }, set: { on in
                try? controller.setEnabled(display.id, on)
            }))
        }
    }

    private var summary: String {
        guard display.isEnabled else { return String(localized: "Off") }
        var parts: [String] = []
        if let scaled = display.scaledTo {
            parts.append(String(localized: "Scaled to \("\(scaled.width) x \(scaled.height)")"))
        } else if let mode = display.mode {
            parts.append(mode.sizeText)
        }
        if let mode = display.mode, mode.hertz > 0 { parts.append(mode.refreshText) }
        if display.rotation != 0 { parts.append("\(display.rotation)°") }
        if let master = display.mirrorOf, let other = controller.display(master) { parts.append(String(localized: "Mirrors \(other.name)")) }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private var levels: some View {
        if let brightness = display.brightness, display.mirrorOf == nil || display.kind == .builtIn {
            LevelRow(title: String(localized: "Brightness"), value: brightness,
                     help: display.brightnessMethod == .software ? String(localized: "This monitor does not answer over DDC, so the picture is darkened instead.") : nil) {
                controller.setBrightness(display.id, $0)
            }
        }
        if let contrast = display.contrast {
            LevelRow(title: String(localized: "Contrast"), value: Double(contrast) / 100) { controller.setLevel(display.id, .contrast, percent: Int(($0 * 100).rounded())) }
        }
        if let volume = display.volume {
            LevelRow(title: String(localized: "Volume"), value: Double(volume) / 100) { controller.setLevel(display.id, .volume, percent: Int(($0 * 100).rounded())) }
        }
    }

    /// The size and refresh rate; while the display is scaled, the scaled size instead. Scaling,
    /// turning, the main display and mirroring are in the "more" menu at the end.
    private var arrangement: some View {
        HStack(spacing: Space.s) {
            if display.scaledTo != nil {
                PillMenu(title: display.scaledTo.map { "\($0.width) x \($0.height)" } ?? "", symbol: "arrow.up.left.and.arrow.down.right") {
                    ScaleChoices(controller: controller, display: display)
                }
            } else if display.mirrorOf == nil, !display.modes.isEmpty {
                SizeMenu(controller: controller, display: display)
                if let mode = display.mode, DisplayModeCatalog.refreshRates(in: display.modes, like: mode).count > 1 {
                    PillMenu(title: mode.refreshText, symbol: "arrow.trianglehead.2.clockwise") {
                        ForEach(DisplayModeCatalog.refreshRates(in: display.modes, like: mode), id: \.self) { hertz in
                            MenuChoice(title: "\(hertz) Hz", checked: hertz == mode.hertz) { try? controller.setRefresh(display.id, hertz: hertz) }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            MoreMenu(controller: controller, display: display)
        }
    }
}

extension DisplayInfo {
    /// A monitor or the built-in display with HiDPI modes: one that can be drawn at any size.
    var canScale: Bool { kind != .virtual && modes.contains(where: \.isHiDPI) && ScaledDisplaySpec.nativeSize(of: modes) != nil }
}

/// A level from 0 to 100: a label, a slider and the percentage.
private struct LevelRow: View {
    let title: String
    let value: Double
    var help: String?
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Text(title).font(.role(.detail)).foregroundStyle(Ink.secondary).frame(width: DisplayStyle.levelLabelWidth, alignment: .leading)
            TrackSlider(value: value, range: 0...1, fill: Brand.lavender, onChange: onChange).accessibilityLabel(title)
            Text(verbatim: "\(Int((value * 100).rounded()))%").font(.role(.detail).monospacedDigit()).foregroundStyle(Ink.tertiary)
                .frame(width: DisplayStyle.percentWidth, alignment: .trailing)
        }
        .help(help ?? "")
    }
}

/// The sizes a display offers, HiDPI first; the ones System Settings hides in their own submenu.
private struct SizeMenu: View {
    @ObservedObject var controller: DisplayController
    let display: DisplayInfo

    var body: some View {
        let listed = DisplayModeCatalog.resolutions(display.modes)
        let hidden = DisplayModeCatalog.resolutions(display.modes, all: true).filter { !$0.isListed }
        PillMenu(title: display.mode.map { "\($0.width) x \($0.height)" } ?? String(localized: "Size"), symbol: "rectangle.expand.vertical") {
            ForEach(listed) { resolution in choice(resolution) }
            if !hidden.isEmpty {
                Divider()
                Menu(String(localized: "More Sizes")) {
                    ForEach(hidden) { resolution in choice(resolution) }
                }
            }
        }
    }

    private func choice(_ resolution: DisplayResolution) -> some View {
        let current = display.mode.map { $0.size == resolution.size && $0.isHiDPI == resolution.isHiDPI } ?? false
        return MenuChoice(title: resolution.text, checked: current) {
            try? controller.setSize(display.id, size: resolution.size, hiDPI: resolution.isHiDPI, hertz: nil)
        }
    }
}

/// The sizes a display can be drawn at through a HiDPI virtual display, and the way back.
private struct ScaleChoices: View {
    @ObservedObject var controller: DisplayController
    let display: DisplayInfo

    var body: some View {
        let choices = ScaledDisplaySpec.nativeSize(of: display.modes).map(ScaledDisplaySpec.choices(native:)) ?? []
        Section(String(localized: "Draw at Any Size (HiDPI)")) {
            ForEach(choices, id: \.self) { size in
                MenuChoice(title: "\(size.width) x \(size.height)", checked: display.scaledTo == size) { scale(size) }
            }
        }
        if display.scaledTo != nil {
            Divider()
            Button(String(localized: "Stop Scaling")) { scale(nil) }
        }
    }

    private func scale(_ size: DisplaySize?) {
        let id = display.id
        Task { try? await controller.setScale(id, size) }
    }
}

/// Turning, the main display, mirroring, and removing a virtual display.
private struct MoreMenu: View {
    @ObservedObject var controller: DisplayController
    let display: DisplayInfo

    var body: some View {
        let others = controller.displays.filter { $0.id != display.id && $0.isEnabled && $0.mirrorOf == nil }
        Menu {
            if !display.isMain {
                Button(String(localized: "Make Main Display")) { try? controller.makeMain(display.id) }
            }
            if display.canRotate {
                Menu(String(localized: "Rotation")) {
                    ForEach(DisplayInfo.rotations, id: \.self) { degrees in
                        MenuChoice(title: degrees == 0 ? String(localized: "Standard") : "\(degrees)°", checked: display.rotation == degrees) {
                            try? controller.rotate(display.id, degrees: degrees)
                        }
                    }
                }
            }
            if display.scaledTo == nil, display.mirrorOf == nil, display.canScale {
                Menu(String(localized: "Scale")) { ScaleChoices(controller: controller, display: display) }
                    .help(String(localized: "Draws the display at the chosen size, sharp, through a virtual display; macOS scales the picture to the panel."))
            }
            if display.scaledTo == nil, !others.isEmpty || display.mirrorOf != nil {
                Menu(String(localized: "Mirror")) {
                    MenuChoice(title: String(localized: "Off"), checked: display.mirrorOf == nil) { try? controller.mirror(display.id, of: nil) }
                    ForEach(others) { other in
                        MenuChoice(title: other.name, checked: display.mirrorOf == other.id) { try? controller.mirror(display.id, of: other.id) }
                    }
                }
            }
            if let virtualID = display.virtualID {
                Divider()
                Button(String(localized: "Remove Virtual Display"), role: .destructive) { controller.removeVirtual(virtualID) }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.role(.body)).foregroundStyle(Ink.secondary)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(String(localized: "More"))
    }
}

/// Adds a virtual display of a common size, HiDPI or not.
struct AddVirtualDisplayMenu: View {
    @ObservedObject var controller: DisplayController

    var body: some View {
        PillMenu(title: String(localized: "Add Virtual Display"), symbol: "plus") {
            Section(String(localized: "HiDPI")) {
                ForEach(VirtualDisplaySpec.presets, id: \.self) { size in
                    Button { _ = try? controller.addVirtual(size: size, hiDPI: true) } label: { Text(verbatim: "\(size.width) x \(size.height)") }
                }
            }
            Section(String(localized: "Standard")) {
                ForEach(VirtualDisplaySpec.presets, id: \.self) { size in
                    Button { _ = try? controller.addVirtual(size: size, hiDPI: false) } label: { Text(verbatim: "\(size.width) x \(size.height)") }
                }
            }
        }
    }
}
