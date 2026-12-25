import SwiftUI

struct MacShortcutsView: View {
    @Bindable var list: MacShortcutList
    @State private var draft = MacShortcut()

    var body: some View {
        List {
            Section("New Shortcut") {
                TextField("Name (Optional)", text: $draft.name)
                TextField("Mac App (Optional)", text: $draft.appName)
                Picker("Key", selection: $draft.keysym) {
                    ForEach(MacShortcut.keys) { Text(verbatim: $0.name).tag($0.keysym) }
                }
                ForEach(ModifierKey.allCases) { modifier in
                    Toggle(isOn: isOn(modifier)) { Label { Text(modifier.title) } icon: { Image(systemName: modifier.symbolName) } }
                }
                Button("Add \(draft.keyText)", systemImage: "plus", action: add)
            }
            if !list.shortcuts.isEmpty {
                Section {
                    ForEach(list.shortcuts) { shortcut in
                        LabeledContent {
                            Text(verbatim: shortcut.name.isEmpty ? "" : shortcut.keyText)
                        } label: {
                            Text(verbatim: shortcut.title)
                            if !shortcut.appName.isEmpty { Text(verbatim: shortcut.appName) }
                        }
                    }
                    .onDelete { list.shortcuts.remove(atOffsets: $0) }
                    .onMove { list.shortcuts.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    HStack {
                        Text("My Shortcuts")
                        Spacer()
                        EditButton().font(.subheadline)
                    }
                }
            }
        }
    }

    private func isOn(_ modifier: ModifierKey) -> Binding<Bool> {
        Binding {
            draft.modifiers.contains(modifier)
        } set: { isOn in
            if isOn { draft.modifiers.insert(modifier) } else { draft.modifiers.remove(modifier) }
        }
    }

    private func add() {
        draft.appName = draft.appName.trimmingCharacters(in: .whitespaces)
        list.shortcuts.append(draft)
        draft = MacShortcut()
    }
}
