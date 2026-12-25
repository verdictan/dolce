import SwiftUI

/// Stays on the screen while the keyboard is closed.
struct KeyboardButton: View {
    let session: RemoteSession

    var body: some View {
        Button("Keyboard", systemImage: "keyboard") { session.isKeyboardVisible = true }
            .labelStyle(.iconOnly)
            .buttonStyle(SessionButtonStyle())
    }
}
