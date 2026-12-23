import SwiftUI

struct GestureGuide: View {
    struct Item: Identifiable {
        let action: LocalizedStringResource
        let gesture: LocalizedStringResource
        let symbolName: String

        var id: String { action.key }

        init(_ action: LocalizedStringResource, _ gesture: LocalizedStringResource, _ symbolName: String) {
            self.action = action
            self.gesture = gesture
            self.symbolName = symbolName
        }
    }

    @Bindable var session: RemoteSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Pointer", selection: $session.pointerMode) {
                        ForEach(PointerMode.allCases) { Text($0.title) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text(session.pointerMode.summary)
                }
                Section {
                    ForEach(session.pointerMode.gestures) { item in
                        Label {
                            VStack(alignment: .leading) {
                                Text(item.action)
                                Text(item.gesture).font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: item.symbolName)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .navigationTitle("Gestures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
