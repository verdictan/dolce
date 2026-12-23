import SwiftUI

struct ShortcutsMenu: View {
    let session: RemoteSession
    @State var failure: String?

    var body: some View {
        Menu {
            ShortcutsMenuItems(session: session, failure: $failure)
        } label: {
            Label("Shortcuts", systemImage: "macwindow.on.rectangle")
        }
        .menuStyle(.button)
        .buttonStyle(SessionButtonStyle())
        .alert("Cannot Copy", item: $failure) { _ in
            Button("OK") {}
        } message: {
            Text($0)
        }
    }
}

struct ShortcutsMenuItems: View {
    let session: RemoteSession
    @Binding var failure: String?

    var body: some View {
        shortcut("Spotlight", "magnifyingglass", Keysym.space, [.command])
        shortcut("Mission Control", "rectangle.3.group", Keysym.up, [.control])
        shortcut("Previous App", "square.on.square", Keysym.tab, [.command])
        Divider()
        Button("Copy Clipboard to Mac", systemImage: "document.on.clipboard", action: copyClipboard)
        Divider()
        shortcut("Lock Mac", "lock", 0x71, [.control, .command])
    }

    private func copyClipboard() {
        guard let text = session.pasteboard.string else {
            failure = String(localized: "Dolce did not get text from the clipboard of this device.")
            return
        }
        session.sendClipboard(text)
    }

    private func shortcut(
        _ title: LocalizedStringKey, _ symbolName: String, _ keysym: UInt32, _ modifiers: [ModifierKey]
    ) -> some View {
        Button(title, systemImage: symbolName) { session.press(keysym, with: modifiers) }
    }
}
