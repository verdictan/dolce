import SwiftUI

struct ShortcutsMenu: View {
    @Bindable var session: RemoteSession
    @State var failure: String?
    @State private var showsGestures = false
    @State private var showsDetails = false

    var body: some View {
        Menu {
            ShortcutsMenuItems(session: session, failure: $failure)
            Divider()
            if UIDevice.current.userInterfaceIdiom == .pad {
                Toggle(
                    "Double-Tap Pencil to Right-Click", systemImage: "applepencil.tip",
                    isOn: $session.rightClicksWithPencilTap
                )
            }
            Button("Practice Gestures", systemImage: "hand.point.up.left", action: session.repeatGestureLessons)
            Button("Touch Gestures", systemImage: "hand.draw") { showsGestures = true }
            Button("Connection Details", systemImage: "gauge.with.dots.needle.50percent") { showsDetails = true }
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
        .sheet(isPresented: $showsDetails) {
            NavigationStack {
                ConnectionDetails(session: session)
                    .navigationTitle("Connection Details")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showsDetails = false } }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("Cannot Paste", item: $failure) { _ in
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
        Button("Copy", systemImage: "document.on.document", action: session.copy)
        Button("Copy Files", systemImage: "folder", action: session.copyFiles)
        Button("Paste", systemImage: "document.on.clipboard", action: paste)
        Divider()
        shortcut("Spotlight", "magnifyingglass", Keysym.space, [.command])
        shortcut("Mission Control", "rectangle.3.group", Keysym.up, [.control])
        shortcut("Previous App", "square.on.square", Keysym.tab, [.command])
        Divider()
        shortcut("Lock Mac", "lock", 0x71, [.control, .command])
    }

    private func paste() {
        guard !session.paste() else { return }
        failure = String(localized: "Dolce cannot read the clipboard of this device. Go to Settings > Apps > Dolce > Paste from Other Apps, and select Ask or Allow.")
    }

    private func shortcut(
        _ title: LocalizedStringKey, _ symbolName: String, _ keysym: UInt32, _ modifiers: [ModifierKey]
    ) -> some View {
        Button(title, systemImage: symbolName) { session.press(keysym, with: modifiers) }
    }
}
