import SwiftUI

struct MacsView: View {
    let store: MacStore
    @State private var browser = MacBrowser()
    @State private var current: MacPage.ID?
    @State private var editor: MacEditor.Draft?
    @State private var session: RemoteSession?
    @State private var macToRepair: SavedMac?
    @State private var failure: String?
    @Environment(\.scenePhase) private var scenePhase

    private var pages: [MacPage] {
        let saved = Set(store.macs.map(\.address))
        return store.macs.map(MacPage.saved) + browser.nearby.filter { !saved.contains($0) }.map(MacPage.nearby)
    }

    var body: some View {
        let pages = pages
        Group {
            if store.isUnreadable {
                UnreadableMacsView(delete: deleteUnreadableList)
            } else if pages.isEmpty {
                NoMacsView(isBlocked: browser.isBlocked) { editor = MacEditor.Draft() }
            } else {
                VStack {
                    MacPager(
                        pages: pages, pictures: store.pictures, current: $current, open: open, edit: edit, delete: delete
                    )
                    if browser.isBlocked { LocalNetworkLink().padding(.bottom) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, alignment: .trailing, spacing: 0) {
            if !store.isUnreadable {
                Button("Add Mac", systemImage: "plus") { editor = MacEditor.Draft() }
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .padding(.horizontal)
            }
        }
        .background(Color(.systemBackground))
        .alert("Cannot Delete", item: $failure) { _ in
            Button("OK") {}
        } message: {
            Text($0)
        }
        .sheet(item: $editor) { draft in
            MacEditor(draft: draft) { mac, password in
                try store.save(mac, password: password)
            } delete: {
                try store.delete(id: draft.id)
            } onSaved: { mac in
                editor = nil
                current = .saved(mac.id)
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

    private func open(_ page: MacPage) {
        switch page {
        case .saved(let mac): open(mac)
        case .nearby(let address): editor = MacEditor.Draft(address: address)
        }
    }

    private func open(_ mac: SavedMac) {
        guard let password = PasswordVault.password(for: mac.id) else { return edit(mac, connectsAfterSaving: true) }
        session = RemoteSession(mac: mac, password: password, pictures: store.pictures)
    }

    private func edit(_ mac: SavedMac) { edit(mac, connectsAfterSaving: false) }

    private func edit(_ mac: SavedMac, connectsAfterSaving: Bool) {
        editor = MacEditor.Draft(
            mac: mac, password: PasswordVault.password(for: mac.id) ?? "", connectsAfterSaving: connectsAfterSaving
        )
    }

    private func delete(_ mac: SavedMac) {
        do {
            try store.delete(id: mac.id)
        } catch {
            failure = error.localizedDescription
        }
    }

    private func deleteUnreadableList() {
        do {
            try store.deleteUnreadableList()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func repairMac() {
        guard let mac = macToRepair else { return }
        macToRepair = nil
        edit(mac, connectsAfterSaving: true)
    }
}
