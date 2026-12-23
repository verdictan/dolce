import SwiftUI

struct ShortcutsMenu: View {
    let session: RemoteSession
    @State private var failure: String?

    var body: some View {
        Menu {
            shortcut("Spotlight", "magnifyingglass", Keysym.space, [.command])
            shortcut("Mission Control", "rectangle.3.group", Keysym.up, [.control])
            shortcut("Previous App", "square.on.square", Keysym.tab, [.command])
            Divider()
            Button("Copy Clipboard to Mac", systemImage: "document.on.clipboard", action: copyClipboard)
            Divider()
            shortcut("Lock Mac", "lock", 0x71, [.control, .command])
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

    private func copyClipboard() {
        guard let text = UIPasteboard.general.string else {
            failure = String(localized: "Dolce did not get text from the clipboard of this device.")
            return
        }
        do {
            try session.sendClipboard(text)
        } catch {
            failure = error.localizedDescription
        }
    }

    private func shortcut(
        _ title: LocalizedStringKey, _ symbolName: String, _ keysym: UInt32, _ modifiers: [ModifierKey]
    ) -> some View {
        Button(title, systemImage: symbolName) { session.press(keysym, with: modifiers) }
    }
}
