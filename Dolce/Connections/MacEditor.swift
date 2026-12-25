import SwiftUI

struct MacEditor: View {
    private enum Field { case host, port, name, username, password }

    private let original: Draft
    @State private var draft: Draft
    let nearby: [SavedMac.Address]
    let isBlocked: Bool
    let save: (SavedMac, String) throws -> Void
    let delete: () throws -> Void
    let onSaved: (SavedMac) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var failure: String?
    @State private var isConfirmingDelete = false

    init(
        draft: Draft, nearby: [SavedMac.Address] = [], isBlocked: Bool = false, save: @escaping (SavedMac, String) throws -> Void, delete: @escaping () throws -> Void,
        onSaved: @escaping (SavedMac) -> Void
    ) {
        original = draft
        _draft = State(initialValue: draft)
        self.nearby = nearby
        self.isBlocked = isBlocked
        self.save = save
        self.delete = delete
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            Form {
                macSection
                loginSection
                modeSection
                optionsSection
                if draft.isSaved { Section { deleteButton } }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(original.title)
            .navigationBarTitleDisplayMode(.inline)
            .submitLabel(.next)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.connectsAfterSaving ? "Connect" : "Save", action: submit)
                        .buttonStyle(.glassProminent)
                        .disabled(draft.mac == nil)
                }
            }
            .onAppear { focus = firstEmptyField }
            .alert("Cannot Complete", item: $failure) { _ in
                Button("OK") {}
            } message: {
                Text($0)
            }
        }
        .presentationSizing(.form)
        .interactiveDismissDisabled(draft != original)
    }

    /// The keyboard comes only for a login, not for a change to a saved Mac.
    private var firstEmptyField: Field? {
        guard draft.connectsAfterSaving else { return nil }
        if draft.discovered == nil, draft.host.isEmpty { return nil }
        return draft.username.isEmpty ? .username : .password
    }

    private func field(
        _ title: LocalizedStringResource, _ id: Field, @ViewBuilder content: () -> some View
    ) -> some View {
        SetupField(title: title, focus: { focus = id }, field: content)
    }

    // MARK: Mac

    private var choices: [SavedMac.Address] {
        guard let discovered = draft.discovered, !nearby.contains(discovered) else { return nearby }
        return [discovered] + nearby
    }

    @ViewBuilder private var macSection: some View {
        if draft.isSaved, let address = draft.discovered {
            Section("Mac") { choiceLabel(address) }
        } else if draft.isSaved {
            Section("Mac") { addressField }
        } else {
            Section("On Your Network") {
                if isBlocked {
                    Text("Dolce needs access to your local network to find Macs.").foregroundStyle(.secondary)
                    LocalNetworkLink()
                } else if choices.isEmpty {
                    MacSearchProgress()
                } else {
                    ForEach(choices, id: \.self, content: choice)
                }
            }
            Section("Or Enter an Address") { addressField }
        }
    }

    private var addressField: some View {
        field("Address", .host) {
            TextField("Address", text: $draft.host, prompt: Text("Host name or IP"))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .host)
                .onSubmit { focus = .username }
                .onChange(of: draft.host) { if !draft.host.isEmpty { draft.choose(nil) } }
        }
    }

    private func choice(_ address: SavedMac.Address) -> some View {
        let isChosen = address == draft.discovered
        return Button {
            draft.choose(address)
            focus = draft.username.isEmpty ? .username : .password
        } label: {
            HStack {
                choiceLabel(address)
                Spacer(minLength: 0)
                if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .accessibilityLabel(address.displayName)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func choiceLabel(_ address: SavedMac.Address) -> some View {
        Label {
            Text(address.displayName).foregroundStyle(Color.primary)
        } icon: {
            Image(systemName: "macbook").foregroundStyle(Color.secondary)
        }
    }

    // MARK: Login

    private var loginSection: some View {
        Section {
            field("User Name", .username) {
                TextField("User Name", text: $draft.username, prompt: Text("Required"))
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .username)
                    .onSubmit { focus = .password }
            }
            field("Password", .password) {
                SecureField("Password", text: $draft.password, prompt: Text("Required"))
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .onSubmit(submit)
                    .submitLabel(.go)
            }
        } header: {
            Text("Login")
        } footer: {
            Text("Log in as you do on the Mac.")
        }
    }

    // MARK: Connection

    private var modeSection: some View {
        Section {
            Picker("Mode", selection: $draft.usesHighPerformance) {
                Text("High Performance").tag(true)
                Text("Standard").tag(false)
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } header: {
            Text("Mode")
        } footer: {
            if draft.usesHighPerformance {
                Text("Smooth video, sound and full encryption. The Mac screen goes blank. If this mode is not available, Dolce uses Standard.")
            } else {
                Text("The Mac screen goes blank when the Dolce keyboard opens. With a hardware keyboard, it stays on. Movement is much slower, and there is no sound. Only the login is encrypted. On other networks, use a VPN.")
            }
        }
    }

    private var optionsSection: some View {
        Section {
            field("Name", .name) {
                TextField("Name", text: $draft.name, prompt: Text(draft.suggestedName ?? String(localized: "Optional")))
                    .focused($focus, equals: .name)
                    .submitLabel(.done)
            }
            if draft.discovered == nil {
                field("Port", .port) {
                    TextField("Port", text: $draft.port)
                        .keyboardType(.numberPad)
                        .focused($focus, equals: .port)
                }
            }
        } header: {
            Text("Options")
        } footer: {
            if draft.discovered == nil, !draft.isPortValid {
                Text("The port must be a number from 1 to 65535.").foregroundStyle(.red)
            }
        }
    }

    private var deleteButton: some View {
        Button("Delete Mac", role: .destructive) { isConfirmingDelete = true }
            .frame(maxWidth: .infinity)
            .confirmationDialog("Delete \(original.title)?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: deleteMac)
            } message: {
                Text("Dolce removes the address, the password and the picture from this device. The Mac does not change.")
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

    private func deleteMac() {
        do {
            try delete()
            dismiss()
        } catch {
            // SwiftUI can ignore an alert that comes while a dialog closes.
            Task { failure = error.localizedDescription }
        }
    }
}
