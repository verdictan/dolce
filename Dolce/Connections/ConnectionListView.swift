import SwiftUI

struct ConnectionListView: View {
    @State private var store = MacStore()
    @State private var browser = MacBrowser()
    @State private var editor: MacEditor.Draft?
    @State private var session: RemoteSession?
    @State private var macToRepair: SavedMac?
    @Environment(\.scenePhase) private var scenePhase

    private var newNearby: [SavedMac.Address] {
        browser.nearby.filter { address in !store.macs.contains { $0.address == address } }
    }

    var body: some View {
        NavigationStack {
            List {
                if !store.macs.isEmpty {
                    Section("My Macs") {
                        ForEach(store.macs) { mac in
                            SavedMacRow(mac: mac) {
                                open(mac)
                            } edit: {
                                edit(mac)
                            } delete: {
                                store.delete(mac)
                            }
                        }
                    }
                }
                if !newNearby.isEmpty {
                    Section("On This Network") {
                        ForEach(newNearby, id: \.self) { address in
                            Button { editor = MacEditor.Draft(address: address) } label: {
                                LabeledContent {
                                    Text("Set Up").foregroundStyle(.tint)
                                } label: {
                                    Label {
                                        Text(address.displayName).font(.headline)
                                    } icon: {
                                        Image(systemName: "macbook").foregroundStyle(.tint)
                                    }
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
                if !store.macs.isEmpty, newNearby.isEmpty, browser.isBlocked {
                    Section { LocalNetworkLink() }
                }
            }
            .overlay {
                if store.macs.isEmpty, newNearby.isEmpty {
                    NoMacsView(isBlocked: browser.isBlocked) { editor = MacEditor.Draft() }
                }
            }
            .animation(.default, value: newNearby)
            .navigationTitle("Macs")
            .toolbar {
                Button("Add Mac", systemImage: "plus") { editor = MacEditor.Draft() }
            }
        }
        .sheet(item: $editor) { draft in
            MacEditor(draft: draft) { mac, password in
                try store.save(mac, password: password)
            } onSaved: { mac in
                editor = nil
                if draft.connectsAfterSaving { open(mac) }
            }
        }
        .fullScreenCover(item: $session, onDismiss: repairMac) { session in
            SessionView(session: session) { macToRepair = session.mac }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: browser.start()
            case .background: browser.stop()
            default: break
            }
        }
    }

    private func open(_ mac: SavedMac) {
        guard let password = PasswordVault.password(for: mac.id) else { return edit(mac, connectsAfterSaving: true) }
        session = RemoteSession(mac: mac, password: password)
    }

    private func edit(_ mac: SavedMac, connectsAfterSaving: Bool = false) {
        editor = MacEditor.Draft(
            mac: mac, password: PasswordVault.password(for: mac.id) ?? "", connectsAfterSaving: connectsAfterSaving
        )
    }

    private func repairMac() {
        guard let mac = macToRepair else { return }
        macToRepair = nil
        edit(mac, connectsAfterSaving: true)
    }
}
