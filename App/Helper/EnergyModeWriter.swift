import Foundation
import ToolsmithKit

/// Sets macOS's energy mode the way System Settings → Battery does, through `pmset`. The caller
/// names a mode and a power source; the arguments are built here and nothing else reaches the tool.
enum EnergyModeWriter {
    /// nil when it is set, or why not.
    static func set(_ rawMode: Int, onAdapter: Bool) -> String? {
        guard let mode = EnergyMode(rawValue: rawMode) else { return "Unknown energy mode" }
        guard let capabilities = pmset(["-g", "cap"]),
              let arguments = mode.pmsetArguments(onAdapter: onAdapter, choices: EnergyMode.choices(capabilities: capabilities)) else {
            return "This Mac does not offer this energy mode"
        }
        return pmset(arguments) == nil ? "macOS did not take the energy mode" : nil
    }

    /// The tool's output, or nil when it failed.
    private static func pmset(_ arguments: [String]) -> String? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        process.environment = [:]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
