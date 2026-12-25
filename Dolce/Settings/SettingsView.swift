import SwiftUI

struct SettingsView: View {
    private static let privacyPolicy = URL(string: "https://github.com/verdictan/dolce/blob/main/PRIVACY.md")!
    private static let support = URL(string: "https://github.com/verdictan/dolce/issues")!
    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    let store: MacStore
    var owner = DeviceOwner.system
    var openDemo: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Require Face ID or Passcode", systemImage: "lock", isOn: Binding {
                        store.requiresOwner
                    } set: { isOn in
                        Task { await setRequiresOwner(isOn) }
                    })
                    .disabled(!store.requiresOwner && !owner.canConfirm())
                } footer: {
                    Text("Dolce asks before it connects to a Mac or shows its login.")
                }
                Section {
                    Toggle("Sync Macs with iCloud", systemImage: "icloud", isOn: Bindable(store).syncsWithCloud)
                } footer: {
                    Text("Your devices share the name, address and user name of each Mac. Passwords and pictures stay on this device.")
                }
                Section {
                    Picker("Keyboard Layout", systemImage: "keyboard", selection: Bindable(store).letterLayout) {
                        ForEach(LetterLayout.allCases) { Text(verbatim: $0.name) }
                    }
                } footer: {
                    Text("The places of the letters on the Dolce keyboard. Hold a letter to type an accent.")
                }
                Section {
                    Button("Open the Demo Mac", systemImage: "play.display", action: openDemo)
                } footer: {
                    Text("Try the gestures and the keyboard without a Mac.")
                }
                Section("Touch Gestures") { GestureList() }
                Section {
                    Link("Get Support", destination: Self.support)
                    Link("Privacy Policy", destination: Self.privacyPolicy)
                    NavigationLink("Acknowledgements") { AcknowledgementsView() }
                } footer: {
                    Text("Dolce \(Self.version)")
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
        }
    }

    private func setRequiresOwner(_ isOn: Bool) async {
        guard await owner.confirm(String(localized: "Change the protection of your Macs")) else { return }
        store.requiresOwner = isOn
    }
}
