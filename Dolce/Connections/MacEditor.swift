import SwiftUI

struct MacEditor: View {
    private enum Field { case name, host, port, username, password }

    @State private var draft: Draft
    let save: (SavedMac, String) throws -> Void
    let onSaved: (SavedMac) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var failure: String?

    init(
        draft: Draft, save: @escaping (SavedMac, String) throws -> Void, onSaved: @escaping (SavedMac) -> Void
    ) {
        _draft = State(initialValue: draft)
        self.save = save
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if draft.discovered == nil {
                        TextField("Address", text: $draft.host, prompt: Text("Host name or IP address"))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .host)
                        LabeledContent("Port") {
                            TextField("Port", text: $draft.port)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .focused($focus, equals: .port)
                        }
                    }
                    TextField("Name", text: $draft.name, prompt: Text("Name (optional)"))
                        .focused($focus, equals: .name)
                }
                Section {
                    TextField("User Name", text: $draft.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .username)
                    SecureField("Password", text: $draft.password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                } header: {
                    Text("Mac Account")
                } footer: {
                    Text("Use the name and password that you use to log in to the Mac. Dolce keeps the password in the Keychain of this device.")
                }
                Section {
                    Picker("Mode", selection: $draft.mode) {
                        ForEach(ConnectionMode.allCases) { mode in
                            VStack(alignment: .leading) {
                                Text(mode.title)
                                Text(mode.summary).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Mode")
                } footer: {
                    Text(draft.mode.details)
                }
            }
            .submitLabel(.next)
            .onSubmit(focusNextField)
            .navigationTitle(draft.name.isEmpty ? String(localized: "Add Mac") : draft.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.connectsAfterSaving ? "Connect" : "Save", action: submit).disabled(draft.mac == nil)
                }
            }
            .alert("Cannot Save", item: $failure) { _ in
                Button("OK") {}
            } message: {
                Text($0)
            }
        }
    }

    private func focusNextField() {
        if focus == .password { return submit() }
        focus = switch focus {
        case .host, .port: .name
        case .name: .username
        case .username: .password
        default: nil
        }
    }

    private func submit() {
        guard let mac = draft.mac else { return }
        do {
            try save(mac, draft.password)
            onSaved(mac)
        } catch {
            failure = error.localizedDescription
        }
    }
}
