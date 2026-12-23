import SwiftUI

struct ShortcutsMenu: View {
    let session: RemoteSession

    var body: some View {
        Menu {
            shortcut("Spotlight", "magnifyingglass", Keysym.space, [.command])
            shortcut("Mission Control", "rectangle.3.group", Keysym.up, [.control])
            shortcut("Previous App", "square.on.square", Keysym.tab, [.command])
            Divider()
            Button("Copy Clipboard to Mac", systemImage: "document.on.clipboard") {
                if let text = UIPasteboard.general.string { session.sendClipboard(text) }
            }
            Divider()
            shortcut("Lock Mac", "lock", 0x71, [.control, .command])
        } label: {
            GlassKeyLabel(title: "Mac Shortcuts", symbolName: "macwindow.on.rectangle")
        }
        .buttonStyle(.plain)
    }

    private func shortcut(
        _ title: LocalizedStringKey, _ symbolName: String, _ keysym: UInt32, _ modifiers: [ModifierKey]
    ) -> some View {
        Button(title, systemImage: symbolName) { session.press(keysym, with: modifiers) }
    }
}
