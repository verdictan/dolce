import SwiftUI

struct SessionActions: View {
    let session: RemoteSession
    let close: () -> Void

    var body: some View {
        Group {
            Button("Keyboard", systemImage: "keyboard") { session.isKeyboardVisible = true }
                .buttonStyle(SessionButtonStyle())
            ShortcutsMenu(session: session)
            Button("Disconnect", systemImage: "xmark", role: .destructive, action: close)
                .buttonStyle(SessionButtonStyle())
        }
    }
}
