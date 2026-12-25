import SwiftUI

/// Stays on the screen while the keyboard is closed. In view-only mode, it gives the control back.
struct KeyboardButton: View {
    let session: RemoteSession

    var body: some View {
        Group {
            if session.isViewOnly {
                Button("Stop View Only", systemImage: "eye") { session.setViewOnly(false) }
            } else {
                Button("Keyboard", systemImage: "keyboard") { session.isKeyboardVisible = true }
            }
        }
        .buttonStyle(SessionButtonStyle())
    }
}
