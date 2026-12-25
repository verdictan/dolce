import WidgetKit
import UIKit

extension QuickConnect {
    private static let maximumIconActions = 4

    func request(_ item: UIApplicationShortcutItem) {
        if let id = UUID(uuidString: item.type) { request(id) }
    }

    static func iconActions(for macs: [SavedMac]) -> [UIApplicationShortcutItem] {
        macs.prefix(maximumIconActions).map { mac in
            UIApplicationShortcutItem(
                type: mac.id.uuidString, localizedTitle: mac.name, localizedSubtitle: String(localized: "Connect"),
                icon: UIApplicationShortcutIcon(systemImageName: "desktopcomputer")
            )
        }
    }

    static func offer(_ macs: [SavedMac]) {
        let offered = macs.map { OfferedMac(id: $0.id, name: $0.name) }
        UIApplication.shared.shortcutItems = iconActions(for: macs)
        guard offered != OfferedMacs.shared.read() else { return }
        OfferedMacs.shared.write(offered)
        DolceShortcuts.updateAppShortcutParameters()
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}
