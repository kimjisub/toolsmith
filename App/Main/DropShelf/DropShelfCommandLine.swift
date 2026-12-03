import Foundation
import ToolsmithKit

/// `toolsmith shelf …`: the shelf's actions through the same controller as the screen.
extension DropShelfModule {
    var commandLine: ModuleCommandLine? {
        ModuleCommandLine(help: CLIHelp.shelf) { [weak self] request in
            guard let self else { return .failure("Drop Shelf is not running.") }
            let command: ShelfCommand
            do {
                command = try ShelfCommand.parse(request.words)
            } catch ShelfCommand.ParseError.usage(let reason) {
                return .usage("\(reason)\n\n\(ShelfCommand.usage)")
            } catch {
                return .usage(ShelfCommand.usage)
            }
            return self.run(command, request: request)
        }
    }

    private func run(_ command: ShelfCommand, request: CLIRequest) -> CLIResponse {
        switch command {
        case .list:
            controller.refresh()
        case .add(let paths):
            let absolute = paths.map(request.absolutePath)
            let missing = absolute.filter { !FileManager.default.fileExists(atPath: $0) }
            guard missing.isEmpty else { return .failure("No such file: \(missing.joined(separator: ", "))") }
            controller.add(files: absolute.map { URL(fileURLWithPath: $0) })
        case .addText(let text):
            controller.add(text: text)
        case .remove(let reference):
            guard let entry = ShelfCommand.entry(reference, in: controller.store.contents) else {
                return .failure("No entry \"\(reference)\" on the shelf. Run: toolsmith shelf list")
            }
            controller.remove(entry.id)
        case .clear(let all):
            controller.clear(keepPinned: !all)
        case .show:
            panel.show()
        case .hide:
            panel.hide()
        }
        let report = ShelfReport(controller.store.contents, imagePath: { self.controller.store.imageURL($0).path })
        return request.wantsJSON ? .json(report) : CLIResponse(output: report.text)
    }
}
