import SwiftUI

struct ShortcutsMenu: View {
    let session: RemoteSession
    @State var failure: String?
    @State private var showsGestures = false

    var body: some View {
        Menu {
            ShortcutsMenuItems(session: session, failure: $failure)
            Divider()
            Button("Touch Gestures", systemImage: "hand.draw") { showsGestures = true }
        } label: {
            Label("Shortcuts", systemImage: "macwindow.on.rectangle")
        }
        .menuStyle(.button)
        .buttonStyle(SessionButtonStyle())
        .sheet(isPresented: $showsGestures) {
            NavigationStack {
                List { GestureList() }
                    .navigationTitle("Touch Gestures")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showsGestures = false } }
                    }
            }
            .presentationDetents([.medium, .large])
        }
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
