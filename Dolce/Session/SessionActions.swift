import SwiftUI

struct SessionActions: View {
    @Bindable var session: RemoteSession
    let hasTrackpadSwitch: Bool
    let close: () -> Void

    var body: some View {
        Group {
            Button("Keyboard", systemImage: "keyboard") { session.isKeyboardVisible = true }
                .buttonStyle(SessionButtonStyle())
            ShortcutsMenu(session: session)
            if hasTrackpadSwitch {
                SessionKey(
                    title: "Use Full Screen as Trackpad", symbolName: "rectangle.and.hand.point.up.left",
                    isOn: session.usesFullTrackpad
                ) { session.usesFullTrackpad.toggle() }
            }
            Button("Disconnect", systemImage: "xmark", role: .destructive, action: close)
                .buttonStyle(SessionButtonStyle())
        }
    }
}
