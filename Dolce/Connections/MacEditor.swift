import SwiftUI

struct MacEditor: View {
    private enum Field { case host, port, sshPort, name, username, password }

    private static let maximumWidth: CGFloat = 560
    private static let portWidth: CGFloat = 96

    private let original: Draft
    @State private var draft: Draft
    let save: (SavedMac, String) throws -> Void
    let delete: () throws -> Void
    let onSaved: (SavedMac) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focus: Field?
    @State private var failure: String?
    @State private var isConfirmingDelete = false

    init(
        draft: Draft, save: @escaping (SavedMac, String) throws -> Void, delete: @escaping () throws -> Void,
        onSaved: @escaping (SavedMac) -> Void
    ) {
        original = draft
        _draft = State(initialValue: draft)
        self.save = save
        self.delete = delete
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(original.title).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        Text("Log in as you do on the Mac.").foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 10)
                    modeTabs
                    if draft.discovered == nil { addressFields }
                    if draft.discovered == nil || draft.isSaved {
                        field("Name", .name) {
                            TextField("Name", text: $draft.name, prompt: Text("Optional"))
                                .focused($focus, equals: .name)
                                .onSubmit { focus = .username }
                        }
                    }
                    accountFields
                    encryption
                    if draft.isSaved { deleteButton }
                }
                .padding(.horizontal, 32)
                .padding(.vertical)
                .frame(maxWidth: Self.maximumWidth)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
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
        .presentationSizing(.page)
        .interactiveDismissDisabled(draft != original)
    }

    /// The keyboard comes only for a login, not for a change to a saved Mac.
    private var firstEmptyField: Field? {
        guard draft.connectsAfterSaving else { return nil }
        if draft.discovered == nil, draft.host.isEmpty { return .host }
        return draft.username.isEmpty ? .username : .password
    }

    private func field(
        _ title: LocalizedStringResource, _ id: Field, @ViewBuilder content: () -> some View
    ) -> some View {
        SetupField(title: title, isFocused: focus == id, focus: { focus = id }, field: content)
    }

    private var addressFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 22)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 20))
            layout {
                field("Address", .host) {
                    TextField("Address", text: $draft.host, prompt: Text("Host name or IP"))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .host)
                        .onSubmit { focus = .name }
                }
                field("Port", .port) {
                    TextField("Port", text: $draft.port)
                        .keyboardType(.numberPad)
                        .focused($focus, equals: .port)
                        .onSubmit { focus = .name }
                }
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : Self.portWidth)
            }
            if !draft.isPortValid { portWarning }
        }
    }

    @ViewBuilder
    private var accountFields: some View {
        field("User Name", .username) {
            TextField("User Name", text: $draft.username, prompt: Text(verbatim: ""))
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .username)
                .onSubmit { focus = .password }
        }
        field("Password", .password) {
            SecureField("Password", text: $draft.password, prompt: Text(verbatim: ""))
                .textContentType(.password)
                .focused($focus, equals: .password)
                .onSubmit(submit)
                .submitLabel(.go)
        }
    }

    private var encryption: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Encrypt Standard Mode", isOn: $draft.usesSSH.animation())
            Text("Standard mode then goes through SSH. On the Mac, open System Settings > General > Sharing. Then turn on Remote Login.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if draft.usesSSH, draft.discovered == nil {
                field("SSH Port", .sshPort) {
                    TextField("SSH Port", text: $draft.sshPort).keyboardType(.numberPad).focused($focus, equals: .sshPort)
                }
                if !draft.isSSHPortValid { portWarning }
            }
        }
    }

    private var portWarning: some View {
        Text("The port must be a number from 1 to 65535.").font(.subheadline).foregroundStyle(.red)
    }

    private var modeTabs: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Mode", selection: $draft.usesHighPerformance) {
                Text("High Performance").tag(true)
                Text("Standard").tag(false)
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            Group {
                if draft.usesHighPerformance {
                    Text("Smooth video, sound and full encryption. The Mac screen goes blank. If this mode is not available, Dolce uses Standard.")
                } else {
                    Text("The Mac screen goes blank when the Dolce keyboard opens. With a hardware keyboard, it stays on. Movement is much slower, and there is no sound. Only the login is encrypted, but you can encrypt all data below.")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private var deleteButton: some View {
        Button("Delete Mac", role: .destructive) { isConfirmingDelete = true }
            .frame(minHeight: 44)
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
