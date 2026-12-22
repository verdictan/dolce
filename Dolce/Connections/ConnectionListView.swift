import SwiftUI

struct ConnectionListView: View {
    @State private var store = MacStore()
    @State private var browser = MacBrowser()
    @State private var editor: MacEditor.Draft?
    @State private var session: RemoteSession?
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
                            Button { open(mac) } label: {
                                MacRow(
                                    name: mac.name,
                                    detail: mac.usesHighPerformance
                                        ? String(localized: "\(mac.address.summary), High Performance")
                                        : mac.address.summary
                                )
                            }
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { store.delete(mac) }
                                Button("Edit", systemImage: "pencil") { edit(mac) }
                            }
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { edit(mac) }
                                Button("Delete", systemImage: "trash", role: .destructive) { store.delete(mac) }
                            }
                        }
                    }
                }
                Section {
                    ForEach(newNearby, id: \.self) { address in
                        Button { editor = MacEditor.Draft(address: address) } label: {
                            MacRow(name: address.displayName, detail: String(localized: "Tap to set up"))
                        }
                    }
                    if newNearby.isEmpty {
                        Text(browser.isBlocked
                            ? "Allow Local Network access for Dolce in Settings to find Macs."
                            : "No other Macs found.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("On This Network")
                } footer: {
                    Text("On the Mac, turn on Screen Sharing in System Settings > General > Sharing.")
                }
            }
            .navigationTitle("Dolce")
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
        .fullScreenCover(item: $session) { SessionView(session: $0) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: browser.start()
            case .background: browser.stop()
            default: break
            }
        }
    }

    private func open(_ mac: SavedMac) {
        guard let password = PasswordVault.password(for: mac.id) else { return edit(mac) }
        session = RemoteSession(mac: mac, password: password)
    }

    private func edit(_ mac: SavedMac) {
        editor = MacEditor.Draft(mac: mac, password: PasswordVault.password(for: mac.id) ?? "")
    }
}

private struct MacRow: View {
    let name: String
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "macbook")
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .foregroundStyle(Color.primary)
    }
}
