import SwiftUI
import ToolsmithKit

/// The shelf's groups on its settings page: when it comes out and where, what dragging out does, and its contents.
struct DropShelfSettingsGroups: View {
    @ObservedObject var controller: DropShelfController

    var body: some View {
        SettingsSection(title: String(localized: "Coming Out"),
                        footer: String(localized: "The menu bar, the launcher (Show Drop Shelf) and its shortcut bring it out at any time. A shelf that came out for a drag goes away when the drag ends and the pointer is not on it.")) {
            PickerRow(title: String(localized: "Comes out"), selection: Binding(get: { controller.options.trigger }, set: { value in controller.updateOptions { $0.trigger = value } }),
                      options: DropShelfTrigger.allCases, label: Self.label)
            PickerRow(title: String(localized: "Screen edge"), selection: Binding(get: { controller.options.side }, set: { value in controller.updateOptions { $0.side = value } }),
                      options: DropShelfSide.allCases, label: Self.label)
        }
        SettingsSection(title: String(localized: "Dragging Out"),
                        footer: String(localized: "Files stay where they are while on the shelf; dragging one to a folder on the same disk moves it there. Pinned entries stay on the shelf.")) {
            ToggleRow(title: String(localized: "Take an entry off the shelf once it is dragged out"),
                      isOn: Binding(get: { controller.options.removeAfterDragOut }, set: { value in controller.updateOptions { $0.removeAfterDragOut = value } }))
        }
        SettingsSection(title: String(localized: "On the Shelf"),
                        footer: String(localized: "Kept on this Mac between launches. Files that are moved are followed; files that are deleted leave the shelf.")) {
            SettingsRow(title: String(localized: "Entries"), detail: controller.entries.isEmpty ? String(localized: "None")
                        : String(localized: "\(controller.entries.count) entries, \(controller.entries.filter(\.pinned).count) pinned")) {
                RowButton(String(localized: "Clear")) { controller.clear(keepPinned: true) }.disabled(!controller.entries.contains { !$0.pinned })
                RowButton(String(localized: "Clear All"), role: .destructive) { controller.clear(keepPinned: false) }.disabled(controller.entries.isEmpty)
            }
        }
    }

    static func label(_ trigger: DropShelfTrigger) -> String {
        switch trigger {
        case .dragStart: return String(localized: "When dragging starts")
        case .dragToEdge: return String(localized: "When dragging to the screen edge")
        case .manual: return String(localized: "Only when asked")
        }
    }

    static func label(_ side: DropShelfSide) -> String {
        switch side {
        case .left: return String(localized: "Left")
        case .right: return String(localized: "Right")
        }
    }
}
