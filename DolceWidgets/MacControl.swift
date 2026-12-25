import SwiftUI
import WidgetKit

struct MacControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "com.verdictan.dolce.connect", intent: ChooseMacForControl.self) { choice in
            ControlWidgetButton(action: choice.mac.map(ConnectToMac.init) ?? ConnectToMac()) {
                Label(choice.mac?.name ?? String(localized: "Choose a Mac"), systemImage: "desktopcomputer")
            }
        }
        .displayName("Connect to Mac")
        .description("Opens Dolce and connects to a saved Mac.")
        .promptsForUserConfiguration()
    }
}
