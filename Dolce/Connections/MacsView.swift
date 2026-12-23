import SwiftUI

struct MacsView: View {
    let store: MacStore
    var makeSession: (SavedMac, String, MacStore) -> RemoteSession = { mac, password, store in
        RemoteSession(mac: mac, password: password, pictures: store.pictures, defaults: store.defaults)
    }
    @State var browser = MacBrowser()
    @State private var current: MacPage.ID?
    @State private var editor: MacEditor.Draft?
    @State private var session: RemoteSession?
    @State private var showsHelp = false
    @Namespace private var sessionTransition
    @State private var macToRepair: SavedMac?
    @State var failure: String?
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
                NoMacsView(isBlocked: browser.isBlocked, add: addMac)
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
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                barButton("Help", "questionmark") { showsHelp = true }
                Spacer()
                if !store.isUnreadable { barButton("Add Mac", "plus", action: addMac).keyboardShortcut("n") }
            }
            .padding(.horizontal)
        }
        .background(Color(.systemBackground))
        .alert("Cannot Delete", item: $failure) { _ in
            Button("OK") {}
        } message: {
            Text($0)
        }
        .environment(\.sessionTransition, sessionTransition)
        .sheet(isPresented: $showsHelp) { HelpView() }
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
                .navigationTransition(.zoom(sourceID: session.mac.id, in: sessionTransition))
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: browser.start()
            case .background: browser.stop()
            default: break
            }
        }
    }

    private func barButton(
        _ title: LocalizedStringKey, _ symbolName: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbolName).labelStyle(.iconOnly).font(.title3).frame(width: 30, height: 30)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    private func addMac() { editor = MacEditor.Draft() }

    private func open(_ page: MacPage) {
        switch page {
        case .saved(let mac): open(mac)
        case .nearby(let address): editor = MacEditor.Draft(address: address)
        }
    }

    private func open(_ mac: SavedMac) {
        guard let password = store.vault.password(mac.id) else { return edit(mac, connectsAfterSaving: true) }
        session = makeSession(mac, password, store)
    }

    private func edit(_ mac: SavedMac) { edit(mac, connectsAfterSaving: false) }

    private func edit(_ mac: SavedMac, connectsAfterSaving: Bool) {
        editor = MacEditor.Draft(
            mac: mac, password: store.vault.password(mac.id) ?? "", connectsAfterSaving: connectsAfterSaving
        )
    }

    private func delete(_ mac: SavedMac) {
        do {
            try store.delete(id: mac.id)
        } catch {
            showAfterDialog(error)
        }
    }

    private func deleteUnreadableList() {
        do {
            try store.deleteUnreadableList()
        } catch {
            showAfterDialog(error)
        }
    }

    /// SwiftUI can ignore an alert that comes while a dialog closes.
    private func showAfterDialog(_ error: any Error) {
        Task { failure = error.localizedDescription }
    }

    private func repairMac() {
        guard let mac = macToRepair else { return }
        macToRepair = nil
        edit(mac, connectsAfterSaving: true)
    }
}
