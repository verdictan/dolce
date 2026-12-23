import SwiftUI

struct MacEditor: View {
    private enum Field { case host, port, name, username, password }

    private static let maximumWidth: CGFloat = 560
    private static let privacyPolicy = URL(string: "https://github.com/verdictan/dolce/blob/main/PRIVACY.md")!

    @State private var draft: Draft
    let save: (SavedMac, String) throws -> Void
    let delete: () throws -> Void
    let onSaved: (SavedMac) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var failure: String?
    @State private var isConfirmingDelete = false

    init(
        draft: Draft, save: @escaping (SavedMac, String) throws -> Void, delete: @escaping () throws -> Void,
        onSaved: @escaping (SavedMac) -> Void
    ) {
        _draft = State(initialValue: draft)
        self.save = save
        self.delete = delete
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(draft.title).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        Text("Log in as you do on the Mac.").foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 10)
                    if draft.discovered == nil { addressFields }
                    if draft.discovered == nil || draft.isSaved {
                        SetupField(title: "Name") {
                            TextField("Name", text: $draft.name, prompt: Text("Optional"))
                                .focused($focus, equals: .name)
                                .onSubmit { focus = .username }
                        }
                    }
                    accountFields
                    screenSwitch
                    if draft.isSaved { deleteButton }
                    VStack(alignment: .leading, spacing: 0) {
                        Link("Privacy Policy", destination: Self.privacyPolicy).frame(minHeight: 44)
                        NavigationLink("Acknowledgements") { AcknowledgementsView() }.frame(minHeight: 44)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 32)
                .padding(.vertical)
                .frame(maxWidth: Self.maximumWidth)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .submitLabel(.next)
            .safeAreaBar(edge: .bottom) {
                Button(action: submit) {
                    Text(draft.connectsAfterSaving ? "Connect" : "Save")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.glassProminent)
                .disabled(draft.mac == nil)
                .padding(.horizontal, 32)
                .padding(.vertical)
                .frame(maxWidth: Self.maximumWidth)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } }
            }
            .alert("Cannot Complete", item: $failure) { _ in
                Button("OK") {}
            } message: {
                Text($0)
            }
        }
        .presentationSizing(.page)
    }

    @ViewBuilder
    private var addressFields: some View {
        SetupField(title: "Address") {
            TextField("Address", text: $draft.host, prompt: Text("Host name or IP address"))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .host)
                .onSubmit { focus = .name }
        }
        SetupField(title: "Port") {
            TextField("Port", text: $draft.port)
                .keyboardType(.numberPad)
                .focused($focus, equals: .port)
                .onSubmit { focus = .name }
        }
    }

    @ViewBuilder
    private var accountFields: some View {
        SetupField(title: "User Name") {
            TextField("User Name", text: $draft.username, prompt: Text(verbatim: ""))
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .username)
                .onSubmit { focus = .password }
        }
        SetupField(title: "Password") {
            SecureField("Password", text: $draft.password, prompt: Text(verbatim: ""))
                .textContentType(.password)
                .focused($focus, equals: .password)
                .onSubmit(submit)
                .submitLabel(.go)
        }
    }

    private var screenSwitch: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Keep the Mac screen on", isOn: $draft.keepsMacScreenOn).font(.body.weight(.medium))
            Group {
                if draft.keepsMacScreenOn {
                    Text("You get an exact picture without sound. Only the login is encrypted. On other networks, use a VPN.")
                } else {
                    Text("You get smooth video, sound and full encryption. If this is not available, the Mac screen stays on and only the login is encrypted.")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.top, 10)
    }

    private var deleteButton: some View {
        Button("Delete Mac", role: .destructive) { isConfirmingDelete = true }
            .frame(minHeight: 44)
            .confirmationDialog("Delete \(draft.title)?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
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
            failure = error.localizedDescription
        }
    }
}
