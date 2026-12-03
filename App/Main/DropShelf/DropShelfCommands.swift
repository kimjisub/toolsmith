import AppKit
import ToolsmithKit

/// The shelf in the launcher: bring it out (or put it away), put the clipboard on it, clear it.
@MainActor final class DropShelfCommandSource: CommandSource {
    static let section = CommandSection(id: "dropShelf", title: String(localized: "Drop Shelf"), order: 6)
    static let toggleID = "dropShelf.toggle"
    static let addClipboardID = "dropShelf.addClipboard"
    static let clearID = "dropShelf.clear"
    /// ⌥⇧Y
    static let defaultHotkeys: [String: KeyCombo] = [toggleID: KeyCombo(keyCode: 16, modifiers: [.option, .shift])]

    var toggle: () -> Void = {}
    var addClipboard: () -> Void = {}
    var clear: () -> Void = {}

    nonisolated func commands() -> [Command] {
        MainActor.assumeIsolated {
            [Command(id: Self.toggleID, localizedTitle: "Show Drop Shelf", subtitle: nil, keywords: ["shelf", "yoink", "drop", "선반", "보관"],
                     section: Self.section, icon: .symbol("tray.and.arrow.down"), hotkeyID: Self.toggleID, run: { [weak self] in self?.toggle() }),
             Command(id: Self.addClipboardID, localizedTitle: "Put Clipboard on Shelf", subtitle: nil, keywords: ["shelf", "clipboard", "선반", "클립보드"],
                     section: Self.section, icon: .symbol("doc.on.clipboard"), hotkeyID: Self.addClipboardID, run: { [weak self] in self?.addClipboard() }),
             Command(id: Self.clearID, localizedTitle: "Clear Drop Shelf", subtitle: nil, keywords: ["shelf", "clear", "선반", "비우기"],
                     section: Self.section, icon: .symbol("trash"), hotkeyID: Self.clearID, run: { [weak self] in self?.clear() })]
        }
    }

    nonisolated func emptyStateSections() -> [ResultSection] { [] }
}
