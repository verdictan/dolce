import SwiftUI

struct SessionActions: View {
    let session: RemoteSession
    let close: () -> Void

    var body: some View {
        Group {
            KeyboardButton(session: session)
            ShortcutsMenu(session: session)
            Button("Disconnect", systemImage: "xmark", role: .destructive, action: close)
                .buttonStyle(SessionButtonStyle())
        }
    }
}
