import SwiftUI

struct MacEditor: View {
    struct Draft: Identifiable {
        let id: UUID
        var name = ""
        var host = ""
        var port = String(SavedMac.Address.standardPort)
        var username = ""
        var password = ""
        var usesHighPerformance = false
        var discovered: SavedMac.Address?
        var connectsAfterSaving = true

        init(address: SavedMac.Address? = nil) {
            id = UUID()
            discovered = address
            name = address?.displayName ?? ""
        }

        init(mac: SavedMac, password: String) {
            id = mac.id
            name = mac.name
            username = mac.username
            usesHighPerformance = mac.usesHighPerformance
            self.password = password
            connectsAfterSaving = false
            switch mac.address {
            case .bonjour: discovered = mac.address
            case .host(let host, let port):
                self.host = host
                self.port = String(port)
            }
        }

        var mac: SavedMac? {
            let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
            let address: SavedMac.Address
            if let discovered {
                address = discovered
            } else if !host.isEmpty, let port = UInt16(port), port > 0 {
                address = .host(host, port: port)
            } else {
                return nil
            }
            guard !username.isEmpty, !password.isEmpty else { return nil }
            return SavedMac(
                id: id, name: name.isEmpty ? address.displayName : name, address: address, username: username,
                usesHighPerformance: usesHighPerformance
            )
        }
    }

    @State var draft: Draft
    let save: (SavedMac, String) throws -> Void
    let onSaved: (SavedMac) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Mac") {
                    TextField("Name", text: $draft.name)
                    if draft.discovered == nil {
                        TextField("Address", text: $draft.host, prompt: Text("Host name or IP address"))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Port", text: $draft.port).keyboardType(.numberPad)
                    }
                }
                Section {
                    TextField("User Name", text: $draft.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $draft.password).textContentType(.password)
                } header: {
                    Text("Mac Account")
                } footer: {
                    Text(draft.usesHighPerformance
                        ? "The login, screen, sound and key presses are encrypted."
                        : "The login is encrypted. The screen and key presses are not, so use a VPN outside your own network.")
                }
                Section {
                    Toggle("High Performance", isOn: $draft.usesHighPerformance)
                } footer: {
                    Text("Smooth video up to 60 frames per second, with the Mac's sound. The Mac's own screen goes blank, and its windows move to a display that fits this device. Needs a Mac with Apple silicon.")
                }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .navigationTitle(draft.name.isEmpty ? String(localized: "Add Mac") : draft.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.connectsAfterSaving ? "Connect" : "Save", action: submit).disabled(draft.mac == nil)
                }
            }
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
