import Foundation
import ToolsmithKit

/// `toolsmith display …`: the screen's actions through the same controller. Changes made here are
/// not put back after 15 seconds as the screen's risky ones are: a script asked for them.
extension DisplayModule {
    var commandLine: ModuleCommandLine? {
        ModuleCommandLine(help: CLIHelp.display) { [weak self] request in
            guard let controller = self?.controller else { return .failure("Displays is not running.") }
            let command: DisplayCommand
            do {
                command = try DisplayCommand.parse(request.words)
            } catch DisplayCommand.ParseError.usage(let reason) {
                return .usage("\(reason)\n\n\(DisplayCommand.usage)")
            } catch {
                return .usage(DisplayCommand.usage)
            }
            return await DisplayCommandRunner(controller: controller).run(command, json: request.wantsJSON)
        }
    }
}

@MainActor struct DisplayCommandRunner {
    let controller: DisplayController

    func run(_ command: DisplayCommand, json: Bool) async -> CLIResponse {
        controller.refresh()
        do {
            switch command {
            case .list:
                return report(json: json)
            case .modes(let selector, let all):
                let display = try resolve(selector)
                return json ? .json(DisplayModes(display: display, all: all)) : CLIResponse(output: DisplayReport.modesText(display, all: all))
            case .mode(let selector, let size, let hiDPI, let hertz):
                try controller.setSize(try resolve(selector).id, size: size, hiDPI: hiDPI, hertz: hertz, confirm: false)
            case .refresh(let selector, let hertz):
                try controller.setRefresh(try resolve(selector).id, hertz: hertz, confirm: false)
            case .rotate(let selector, let degrees):
                try controller.rotate(try resolve(selector).id, degrees: degrees)
            case .main(let selector):
                try controller.makeMain(try resolve(selector).id)
            case .mirror(let selector, let master):
                let display = try resolve(selector)
                let source = try master.map { try resolve($0) }
                if source?.id == display.id { return .failure("A display cannot mirror itself.") }
                try controller.mirror(display.id, of: source?.id)
            case .enable(let selector, let on):
                try controller.setEnabled(try resolve(selector, includeOff: on).id, on)
            case .level(let selector, let feature, let percent):
                let display = try resolve(selector)
                guard controller.setLevel(display.id, feature, percent: percent) else {
                    return .failure("\(display.name) does not take \(Self.name(feature)) from this app (no answer over DDC).")
                }
                await settle()
                if controller.ignoresLevel(display.id, feature) {
                    return .failure("\(display.name) reports a \(Self.name(feature)) over DDC but ignores changes to it.")
                }
            case .virtualList:
                let virtual = controller.displays.filter { $0.virtualID != nil }
                return json ? .json(DisplayReport(virtual)) : CLIResponse(output: virtual.isEmpty ? "No virtual displays." : DisplayReport(virtual).text)
            case .virtualAdd(let size, let hiDPI, let hertz, let name):
                let spec = try controller.addVirtual(size: size, hiDPI: hiDPI, hertz: hertz, name: name)
                await settle()
                let added = controller.displays.filter { $0.virtualID == spec.id }
                return json ? .json(DisplayReport(added)) : CLIResponse(output: added.isEmpty ? "Added \(spec.name)." : DisplayReport(added).text)
            case .virtualRemove(let text):
                let specs = controller.configuration.virtualDisplays
                let matches = specs.filter { spec in
                    spec.id.uuidString.lowercased().hasPrefix(text.lowercased()) || spec.name.caseInsensitiveCompare(text) == .orderedSame
                        || controller.displays.contains { $0.virtualID == spec.id && "\($0.id)" == text }
                }
                guard matches.count == 1 else {
                    return .failure(matches.isEmpty ? "No virtual display matches \"\(text)\". Run: toolsmith display virtual list"
                                                    : "\"\(text)\" matches more than one virtual display; use its id.")
                }
                controller.removeVirtual(matches[0].id)
                await settle()
                return CLIResponse(output: "Removed \(matches[0].name).")
            case .scale(let selector, let size):
                let display = try resolve(selector)
                guard display.kind != .virtual else { return .failure("A virtual display is not scaled; give it another size with: toolsmith display mode") }
                try await controller.setScale(display.id, size)
            }
        } catch let failure as DisplaySelector.Failure {
            return .failure(DisplaySelector.message(failure))
        } catch {
            return .failure(error.localizedDescription)
        }
        await settle()
        return report(json: json)
    }

    private func resolve(_ selector: DisplaySelector, includeOff: Bool = false) throws -> DisplayInfo {
        try selector.resolve(in: controller.displays, includeOff: includeOff).get()
    }

    /// Displays report a change a moment after it is made.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(800))
        controller.refresh()
    }

    private func report(json: Bool) -> CLIResponse {
        let report = DisplayReport(controller.displays)
        return json ? .json(report) : CLIResponse(output: report.text)
    }

    static func name(_ feature: DDC.Feature) -> String {
        switch feature {
        case .brightness: return "brightness"
        case .contrast: return "contrast"
        case .volume: return "volume"
        }
    }
}

/// `toolsmith display modes … --json`.
private struct DisplayModes: Encodable {
    struct Entry: Encodable {
        var size: String
        var hiDPI: Bool
        var refreshRates: [Int]
        var hidden: Bool
        var current: Bool
    }

    var id: UInt32
    var name: String
    var modes: [Entry]

    init(display: DisplayInfo, all: Bool) {
        id = display.id
        name = display.name
        modes = DisplayModeCatalog.resolutions(display.modes, all: all).map { resolution in
            Entry(size: resolution.size.text, hiDPI: resolution.isHiDPI, refreshRates: resolution.refreshRates, hidden: !resolution.isListed,
                  current: display.mode.map { $0.size == resolution.size && $0.isHiDPI == resolution.isHiDPI } ?? false)
        }
    }
}
