import SwiftUI

struct SavedTextsView: View {
    @Bindable var list: SavedTextList
    @State private var draft = SavedText()

    var body: some View {
        List {
            Section {
                TextField("Name (Optional)", text: $draft.name)
                TextField("Text", text: $draft.text, axis: .vertical)
                    .lineLimit(1...6)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Add Text", systemImage: "plus", action: add).disabled(draft.title.isEmpty)
            } header: {
                Text("New Text")
            } footer: {
                Text("Dolce types this text on the Mac with one tap. Do not save passwords here.")
            }
            if !list.texts.isEmpty {
                Section {
                    ForEach(list.texts) { text in
                        VStack(alignment: .leading) {
                            Text(verbatim: text.title)
                            if !text.name.isEmpty {
                                Text(verbatim: text.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                    .onDelete { list.texts.remove(atOffsets: $0) }
                    .onMove { list.texts.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    HStack {
                        Text("Saved Texts")
                        Spacer()
                        EditButton().font(.subheadline)
                    }
                }
            }
        }
    }

    private func add() {
        list.texts.append(draft)
        draft = SavedText()
    }
}
