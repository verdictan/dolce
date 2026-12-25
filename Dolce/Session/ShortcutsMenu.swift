import SwiftUI

struct ShortcutsMenu: View {
    @Bindable var session: RemoteSession
    @State var failure: String?
    @State private var showsGestures = false
    @State private var showsDetails = false
    @State private var showsShortcuts = false
    @State private var showsDisplays = false
    @State private var showsTexts = false
    @State private var showsPictureText = false

    var body: some View {
        Menu {
            if !session.isViewOnly { ShortcutsMenuItems(session: session, failure: $failure, editTexts: { showsTexts = true }) }
            if PictureTextView.isSupported {
                Button("Copy Text from Picture", systemImage: "text.viewfinder") { showsPictureText = true }
            }
            Button("My Shortcuts", systemImage: "slider.horizontal.3") { showsShortcuts = true }
            if session.canChooseDisplay {
                Button("Choose Display", systemImage: "display.2") { showsDisplays = true }
            }
            Picker("Keyboard Layout", systemImage: "keyboard", selection: $session.letterLayout) {
                ForEach(LetterLayout.allCases) { Text(verbatim: $0.name) }
            }
            .pickerStyle(.menu)
            if PictureInPicture.isSupported {
                Button("Picture in Picture", systemImage: "pip.enter", action: session.pictureInPicture.start)
            }
            Toggle("View Only", systemImage: "eye", isOn: Binding { session.isViewOnly } set: { session.setViewOnly($0) })
            Divider()
            if UIDevice.current.userInterfaceIdiom == .pad {
                Toggle(
                    "Double-Tap Pencil to Right-Click", systemImage: "applepencil.tip",
                    isOn: $session.rightClicksWithPencilTap
                )
            }
            if session.mac.isDemo {
                Button("Practice Gestures", systemImage: "hand.point.up.left", action: session.startGestureLessons)
            }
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
        .sheet(isPresented: $showsShortcuts) {
            NavigationStack {
                MacShortcutsView(list: session.shortcuts)
                    .navigationTitle("My Shortcuts")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showsShortcuts = false } }
                    }
            }
        }
        .sheet(isPresented: $showsTexts) {
            NavigationStack {
                SavedTextsView(list: session.savedTexts)
                    .navigationTitle("Saved Texts")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showsTexts = false } }
                    }
            }
        }
        .sheet(isPresented: $showsPictureText) {
            NavigationStack {
                PictureTextView(session: session)
                    .navigationTitle("Copy Text from Picture")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showsPictureText = false } }
                    }
            }
            .presentationSizing(.page)
        }
        .sheet(isPresented: $showsDisplays) {
            NavigationStack {
                DisplayPicker(session: session)
                    .navigationTitle("Choose Display")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showsDisplays = false } }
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
    let editTexts: () -> Void

    var body: some View {
        Button("Copy", systemImage: "document.on.document", action: session.copy)
        if !session.mac.isDemo { Button("Copy Files", systemImage: "folder", action: session.copyFiles) }
        Button("Paste", systemImage: "document.on.clipboard", action: paste)
        Button("Dictate", systemImage: "mic", action: session.toggleDictation)
        Menu("Saved Texts", systemImage: "text.quote") {
            ForEach(session.savedTexts.texts) { text in
                Button { session.typePlainly(text.text) } label: { Text(verbatim: text.title) }
            }
            Divider()
            Button("Edit Saved Texts", systemImage: "pencil", action: editTexts)
        }
        Divider()
        shortcut("Spotlight", "magnifyingglass", Keysym.space, [.command])
        shortcut("Mission Control", "rectangle.3.group", Keysym.up, [.control])
        shortcut("Previous App", "square.on.square", Keysym.tab, [.command])
        Divider()
        shortcut("Lock Mac", "lock", 0x71, [.control, .command])
        Divider()
        Menu("App Shortcuts", systemImage: "square.grid.2x2") {
            ForEach(AppShortcuts.all(with: session.shortcuts.shortcuts)) { set in
                Menu(set.app) { ForEach(set.shortcuts, content: button) }
            }
        }
        ForEach(session.shortcuts.shortcuts.filter(\.appName.isEmpty), content: button)
    }

    private func button(for shortcut: MacShortcut) -> some View {
        Button {
            session.press(shortcut.keysym, with: ModifierKey.allCases.filter(shortcut.modifiers.contains))
        } label: {
            Text(verbatim: shortcut.title)
            if !shortcut.name.isEmpty { Text(verbatim: shortcut.keyText) }
        }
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
