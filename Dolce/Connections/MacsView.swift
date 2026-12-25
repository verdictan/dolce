import StoreKit
import SwiftUI

struct MacsView: View {
    let store: MacStore
    /// The Mac that a new window opens first.
    var startMac: Binding<SavedMac.ID?> = .constant(nil)
    var makeSession: (SavedMac, String, MacStore) -> RemoteSession = { mac, password, store in
        RemoteSession(mac: mac, password: password, pictures: store.pictures, defaults: store.defaults)
    }
    @State var browser = MacBrowser()
    var quickConnect = QuickConnect.shared
    var owner = DeviceOwner.system
    @State private var editor: MacEditor.Draft?
    @State private var session: RemoteSession?
    @State private var showsSettings = false
    @Namespace private var sessionTransition
    @State private var macToRepair: SavedMac?
    @State private var nextMac: SavedMac?
    @State private var opensDemo = false
    @State private var search = ""
    @State var failure: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    private var nearby: [SavedMac.Address] {
        let saved = Set(store.macs.map(\.address))
        return browser.nearby.filter { !saved.contains($0) }
    }

    private var isEmpty: Bool { store.macs.isEmpty && nearby.isEmpty }

    var body: some View {
        let search = search.trimmingCharacters(in: .whitespaces)
        let macs = store.macs.filter { $0.matches(search) }
        let foundNearby = nearby.filter { search.isEmpty || $0.displayName.localizedStandardContains(search) }
        Group {
            if store.isUnreadable {
                UnreadableMacsView(delete: deleteUnreadableList)
            } else if isEmpty {
                NoMacsView(isBlocked: browser.isBlocked, add: addMac, openDemo: openDemo)
            } else if macs.isEmpty, foundNearby.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                VStack {
                    MacGrid(
                        macs: macs, nearby: foundNearby, pictures: store.pictures, open: open,
                        setUp: { editor = MacEditor.Draft(address: $0) }, edit: edit, delete: delete
                    )
                    if browser.isBlocked { LocalNetworkLink().padding(.bottom) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 12) {
                barButton("Settings", "gearshape") { showsSettings = true }
                Spacer(minLength: 0)
                if !store.isUnreadable, !isEmpty {
                    MacSearchField(text: $search)
                    Spacer(minLength: 0)
                }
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
        .sheet(isPresented: $showsSettings, onDismiss: settingsClosed) {
            SettingsView(store: store, owner: owner) {
                opensDemo = true
                showsSettings = false
            }
        }
        .sheet(item: $editor) { draft in
            MacEditor(draft: draft) { mac, password in
                try store.save(mac, password: password)
            } delete: {
                try store.delete(id: draft.id)
            } onSaved: { mac in
                editor = nil
                if draft.connectsAfterSaving { open(mac) }
            }
        }
        .fullScreenCover(item: $session, onDismiss: sessionClosed) { session in
            SessionView(session: session) { macToRepair = session.mac.isDemo ? nil : session.mac }
                .navigationTransition(.zoom(sourceID: session.mac.id, in: sessionTransition))
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                store.syncWithCloud()
                if quickConnect.requested == nil, let mac = SharedInbox.shared?.takeRequest() { quickConnect.request(mac) }
                let isMacRequested = startMac.wrappedValue != nil || quickConnect.requested != nil
                openStartMac()
                openRequestedMac()
                if !isMacRequested { showOnboarding() }
                // The request for the local network must not cover the demo.
                if session?.mac.isDemo != true { browser.start() }
            case .background: browser.stop()
            default: break
            }
        }
        .onChange(of: quickConnect.requested) { if scenePhase == .active { openRequestedMac() } }
        .onOpenURL { quickConnect.request($0) }
        .onChange(of: store.macs, initial: true) { QuickConnect.offer(store.macs) }
        .task {
            let changes = NotificationCenter.default.notifications(named: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
            for await _ in changes.map({ _ in () }) { store.syncWithCloud() }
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

    /// The first launch shows the gestures on the demo Mac. VoiceOver uses these gestures itself.
    private func showOnboarding() {
        let key = "knowsControls"
        guard !store.defaults.bool(forKey: key), session == nil, editor == nil, !store.isUnreadable, !UIAccessibility.isVoiceOverRunning
        else { return }
        store.defaults.set(true, forKey: key)
        openDemo()
    }

    private func openDemo() {
        let scale = UIDevice.current.userInterfaceIdiom == .phone ? 1.3 : 1
        session = RemoteSession(
            mac: .demo, password: "", pictures: store.pictures, defaults: store.defaults, makeClient: { DemoClient($0, scale: scale) }
        )
    }

    private func settingsClosed() {
        guard opensDemo else { return }
        opensDemo = false
        openDemo()
    }

    private func openRequestedMac() {
        guard let id = quickConnect.take(), !OpenSessions.shared.showWindow(of: id, except: session) else { return }
        show(id)
    }

    private func openStartMac() {
        guard let id = startMac.wrappedValue else { return }
        startMac.wrappedValue = nil
        show(id)
    }

    private func show(_ id: SavedMac.ID) {
        guard let mac = store.macs.first(where: { $0.id == id }) else { return }
        editor = nil
        showsSettings = false
        guard let session else { return open(mac) }
        guard session.mac.id != id else { return }
        nextMac = mac
        session.savePicture()
        self.session = nil
    }

    private func open(_ mac: SavedMac) {
        afterConfirmation(String(localized: "Connect to \(mac.name)")) { connect(to: mac) }
    }

    /// A device without a passcode cannot confirm its owner.
    private func afterConfirmation(_ reason: String, _ action: @escaping () -> Void) {
        guard store.requiresOwner, owner.canConfirm() else { return action() }
        Task { if await owner.confirm(reason) { action() } }
    }

    private func connect(to mac: SavedMac) {
        guard let password = store.vault.password(mac.id) else { return showEditor(mac, connectsAfterSaving: true) }
        session = makeSession(mac, password, store)
    }

    private func edit(_ mac: SavedMac) {
        afterConfirmation(String(localized: "Edit \(mac.name)")) { showEditor(mac, connectsAfterSaving: false) }
    }

    private func showEditor(_ mac: SavedMac, connectsAfterSaving: Bool) {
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

    private func sessionClosed() {
        browser.start()
        if let mac = nextMac {
            nextMac = nil
            open(mac)
        } else if macToRepair != nil {
            repairMac()
        } else if RatingRequest(defaults: store.defaults).take() {
            requestReview()
        }
    }

    private func repairMac() {
        guard let mac = macToRepair else { return }
        macToRepair = nil
        showEditor(mac, connectsAfterSaving: true)
    }
}
