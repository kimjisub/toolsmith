import SwiftUI
import ToolsmithKit

/// The display module's groups on its settings page: the brightness keys, the virtual displays and
/// the scaled monitors. The page's header, shortcuts and permissions are drawn around them.
struct DisplaySettingsGroups: View {
    @ObservedObject var controller: DisplayController

    var body: some View {
        SettingsSection(title: String(localized: "Brightness Keys"),
                        footer: String(localized: "While the pointer is on an external monitor, the keyboard’s brightness keys change that monitor (over DDC, or by darkening the picture). On the built-in display they work as always. Needs Accessibility.")) {
            ToggleRow(title: String(localized: "Brightness keys change external monitors"),
                      isOn: Binding(get: { controller.configuration.brightnessKeys }, set: { controller.setBrightnessKeys($0) }))
            if controller.brightnessKeysNeedAccess {
                SettingsRow(title: String(localized: "Accessibility is not allowed"), detail: String(localized: "Allow it, then turn the switch off and on.")) {
                    RowButton(String(localized: "Allow")) { AccessibilityPermission.prompt() }
                }
            }
        }
        SettingsSection(title: String(localized: "Virtual Displays"),
                        footer: String(localized: "macOS treats a virtual display as a plugged-in monitor while this feature runs: for screen sharing, recording at a set size, or a Mac without a monitor. Its size, rotation and place are set like a monitor’s.")) {
            ForEach(controller.configuration.virtualDisplays) { spec in
                ListRow(title: spec.name, subtitle: "\(spec.size.width) x \(spec.size.height)\(spec.hiDPI ? " HiDPI" : ""), \(spec.refreshRate) Hz",
                        removeLabel: String(localized: "Remove \(spec.name)")) { controller.removeVirtual(spec.id) }
            }
            ActionsRow { AddVirtualDisplayMenu(controller: controller) }
        }
        if !controller.configuration.scaled.isEmpty {
            SettingsSection(title: String(localized: "Scaled Displays"),
                            footer: String(localized: "Each is drawn at its size on a HiDPI virtual display that the monitor shows. Scaling stops when the feature is turned off and starts again when it is turned on.")) {
                ForEach(controller.configuration.scaled, id: \.displayKey) { spec in
                    let display = controller.displays.first { $0.key == spec.displayKey }
                    ListRow(title: display?.name ?? String(localized: "Monitor not connected"), subtitle: "\(spec.size.width) x \(spec.size.height) HiDPI",
                            removeLabel: String(localized: "Stop Scaling")) {
                        controller.forgetScale(spec.displayKey)
                    }
                }
            }
        }
    }
}
