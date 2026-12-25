import dnssd
import Network
import SwiftUI
import XCTest
@testable import Dolce

@MainActor
final class SmallViewTests: XCTestCase {
    private var screen: Screen!
    private var calls: [String] = []

    override func tearDown() async throws { screen?.close() }

    func testLocalNetworkLink() {
        var opened: URL?
        screen = Screen(LocalNetworkLink().environment(\.openURL, OpenURLAction {
            opened = $0
            return .handled
        }))
        screen.press("Open Local Network Settings")
        XCTAssertEqual(opened?.absoluteString, UIApplication.openSettingsURLString)
    }

    func testNoMacs() {
        screen = Screen(NoMacsView(isBlocked: false, add: { self.calls.append("add") }, openDemo: { self.calls.append("demo") }))
        screen.press("Add Mac")
        screen.press("Try the Demo Mac")
        XCTAssertEqual(calls, ["add", "demo"])
        screen.close()
        screen = Screen(NoMacsView(isBlocked: true, add: {}, openDemo: {}))
        screen.waitFor("Dolce needs access to your local network")
        screen.waitFor("Open Local Network Settings")
    }

    func testUnreadableMacs() {
        screen = Screen(UnreadableMacsView { self.calls.append("delete") })
        screen.press("Delete List")
        screen.answerAlert("Delete the list of saved Macs?", "Delete List")
        XCTAssertEqual(calls, ["delete"])
    }

    func testMacMenu() {
        screen = Screen(VStack {
            MacMenu(
                open: { self.calls.append("open") }, edit: { self.calls.append("edit") },
                delete: { self.calls.append("delete") }
            )
        })
        for button in ["Connect", "Edit", "Delete"] { screen.press(button) }
        XCTAssertEqual(calls, ["open", "edit", "delete"])
    }
}

@MainActor
final class MacEditorTests: XCTestCase {
    private var screen: Screen!
    private var saved: [(mac: SavedMac, password: String)] = []
    private var finished: [SavedMac] = []
    private var (deletionAttempts, deletions) = (0, 0)
    private var failure: (any Error)?

    override func tearDown() async throws { screen?.close() }

    private func show(_ draft: MacEditor.Draft, nearby: [SavedMac.Address] = []) {
        screen = Screen(MacEditor(draft: draft, nearby: nearby) { mac, password in
            if let failure = self.failure { throw failure }
            self.saved.append((mac, password))
        } delete: {
            self.deletionAttempts += 1
            if let failure = self.failure { throw failure }
            self.deletions += 1
        } onSaved: {
            self.finished.append($0)
        })
    }

    private func field(_ label: String) -> UITextField? {
        screen.views(UITextField.self).first { field in
            let isVisible = sequence(first: field as UIView, next: \.superview).allSatisfy { !$0.isHidden }
            return isVisible && (field.accessibilityLabel == label || field.placeholder == label)
        }
    }

    private func submit(_ field: UITextField) {
        field.insertText("\n")
        screen.layOut()
    }

    private var savedDraft: MacEditor.Draft {
        MacEditor.Draft(
            mac: SavedMac(id: UUID(), name: "Studio", address: .host("a", port: 5900), username: "ada", usesHighPerformance: true),
            password: "secret", connectsAfterSaving: false
        )
    }

    func testReturnMovesThroughTheFieldsAndSaves() throws {
        show(MacEditor.Draft())
        waitUntil { screen.views(UITextField.self).count == 5 }
        let fields = screen.views(UITextField.self)
        let (host, username, password) = (fields[0], fields[1], fields[2])
        host.becomeFirstResponder()
        screen.layOut()
        host.insertText("10.0.0.2")
        submit(host)
        waitUntil { username.isFirstResponder }
        username.insertText("ada")
        submit(username)
        waitUntil { password.isFirstResponder }
        password.insertText("secret")
        screen.layOut()
        submit(password)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.mac.address, .host("10.0.0.2", port: 5900))
        XCTAssertEqual(saved.first?.password, "secret")
        XCTAssertEqual(finished, saved.map(\.mac))
    }

    func testChooseANearbyMac() {
        show(MacEditor.Draft(), nearby: [.bonjour(name: "Mini", type: "t", domain: "d"), .bonjour(name: "Office", type: "t", domain: "d")])
        screen.press("Mini")
        waitUntil { field("Name")?.text == "Mini" }
        screen.press("Office")
        waitUntil { field("Name")?.text == "Office" }
        waitUntil { field("Port") == nil }
        field("Address")?.becomeFirstResponder()
        screen.layOut()
        field("Address")?.insertText("10.0.0.2")
        waitUntil { field("Port") != nil }
        waitUntil { field("Name")?.text == "" }
        screen.press("Office")
        waitUntil { field("Address")?.text == "" }
    }

    func testABlockedNetwork() {
        screen = Screen(MacEditor(draft: MacEditor.Draft(), isBlocked: true, save: { _, _ in }, delete: {}, onSaved: { _ in }))
        screen.waitFor("Open Local Network Settings")
    }

    func testAChosenMacKeepsATypedName() {
        var draft = MacEditor.Draft()
        draft.name = "Work"
        draft.choose(.bonjour(name: "Mini", type: "t", domain: "d"))
        XCTAssertEqual(draft.name, "Work")
        draft.choose(nil)
        XCTAssertEqual(draft.name, "Work")
    }

    func testAnIncompleteDraftDoesNotSave() {
        show(MacEditor.Draft())
        waitUntil { screen.views(UITextField.self).count == 5 }
        let password = screen.views(UITextField.self)[2]
        password.becomeFirstResponder()
        screen.layOut()
        submit(password)
        XCTAssertEqual(saved.count, 0)
    }

    func testSaveButtonAndFailure() {
        failure = RFBError.timedOut
        show(savedDraft)
        screen.press("Save")
        screen.answerAlert("Cannot Complete", "OK")
        XCTAssertEqual(finished, [])
        failure = nil
        screen.press("Save")
        XCTAssertEqual(finished.map(\.name), ["Studio"])
    }

    func testAcknowledgements() {
        let storage = Storage()
        defer { storage.delete() }
        screen = Screen(SettingsView(store: storage.makeStore()), size: CGSize(width: 402, height: 1800))
        screen.press("Acknowledgements")
        screen.waitFor("Permission is hereby granted")
    }

    /// SwiftUI can ignore an alert that comes directly after a dialog. Thus, other tests examine the alerts.
    func testFailedDelete() {
        failure = RFBError.timedOut
        show(savedDraft)
        screen.press("Delete Mac")
        screen.answerAlert("Delete Studio?", "Delete")
        XCTAssertEqual([deletionAttempts, deletions], [1, 0])
    }

    func testDelete() {
        show(savedDraft)
        screen.press("Delete Mac")
        screen.answerAlert("Delete Studio?", "Delete")
        XCTAssertEqual(deletions, 1)
    }

    func testDiscoveredMacInStandardMode() {
        var draft = MacEditor.Draft()
        draft.choose(.bonjour(name: "Mini", type: "_rfb._tcp", domain: "local."))
        draft.usesHighPerformance = false
        show(draft)
        screen.waitFor("Mini")
        screen.waitFor("The Mac screen goes blank when the Dolce keyboard opens. With a hardware keyboard, it stays on. Movement is much slower, and there is no sound. Only the login is encrypted. On other networks, use a VPN.")
        XCTAssertEqual(screen.views(UITextField.self).count, 4, "The Mac needs no port")
        XCTAssertFalse(screen.shows("Delete Mac"))
        screen.press("Cancel")
    }
}

@MainActor
final class MacGridTests: XCTestCase {
    private let storage = Storage()
    private var calls: [String] = []
    private var screen: Screen!

    override func tearDown() async throws {
        screen?.close()
        storage.delete()
    }

    private func mac(_ name: String) -> SavedMac {
        SavedMac(id: UUID(), name: name, address: .host(name, port: 5900), username: "a", usesHighPerformance: true)
    }

    private func grid(_ macs: [SavedMac]) -> some View {
        MacGrid(
            macs: macs, pictures: storage.pictures, open: { self.calls.append("open \($0.name)") },
            edit: { self.calls.append("edit \($0.name)") },
            delete: { self.calls.append("delete \($0.name)") }
        )
    }

    func testNineMacsFillOnePage() async {
        let macs = (1...9).map { mac("Mac \($0)") }
        await storage.pictures.save(makeImage(), for: macs[0].id)
        for size in [Screen.portrait, CGSize(width: 834, height: 1210), CGSize(width: 1210, height: 834)] {
            calls = []
            screen = Screen(
                grid(macs).environment(\.horizontalSizeClass, size.width > 500 ? .regular : .compact), size: size
            )
            for mac in macs { screen.press("Connect to \(mac.name)") }
            XCTAssertEqual(calls, macs.map { "open \($0.name)" })
            let scroll = screen.views(UIScrollView.self)[0]
            XCTAssertLessThanOrEqual(scroll.contentSize.height, scroll.bounds.height + 1, "\(size)")
            screen.close()
        }
    }

    func testTheGridHasThreeColumns() {
        screen = Screen(grid((1...4).map { mac("Mac \($0)") }))
        let frames = (1...4).compactMap { screen.frame(of: "Connect to Mac \($0)") }
        XCTAssertEqual(frames.count, 4)
        XCTAssertEqual(frames[0].minY, frames[2].minY, accuracy: 1)
        XCTAssertEqual(frames[0].minX, frames[3].minX, accuracy: 1)
        XCTAssertGreaterThan(frames[3].minY, frames[0].maxY)
    }

    func testLargeText() {
        screen = Screen(grid(["One", "Two", "Three"].map(mac)).environment(\.dynamicTypeSize, .accessibility3))
        screen.press("Connect to One")
        XCTAssertEqual(calls, ["open One"])
    }

    func testDeleteFromTheConfirmation() {
        let card = MacCard(
            mac: mac("One"), pictures: storage.pictures, open: {}, edit: {}, delete: { self.calls.append("delete") },
            isConfirmingDelete: true
        )
        screen = Screen(card)
        screen.answerAlert("Delete One?", "Delete")
        XCTAssertEqual(calls, ["delete"])
    }
}

@MainActor
final class MacsViewTests: XCTestCase {
    private let storage = Storage()
    private let browser = MacBrowser { FakeServiceBrowser() }
    private var clients: [FakeClient] = []
    private var sessions: [RemoteSession] = []
    private var screen: Screen!
    private let quickConnect = QuickConnect()
    private var confirmations: [String] = []
    private var isConfirmed = true

    override func tearDown() async throws {
        screen?.close()
        sessions.forEach { $0.disconnect() }
        browser.stop()
        storage.delete()
    }

    private func save(_ name: String, password: String? = "secret") throws -> SavedMac {
        let mac = SavedMac(
            id: UUID(), name: name, address: .host(name, port: 5900), username: "ada", usesHighPerformance: false
        )
        try storage.makeStore().save(mac, password: password ?? "")
        storage.vault.passwords[mac.id] = password
        return mac
    }

    private func show(_ phase: ScenePhase = .active, startMac: Binding<UUID?> = .constant(nil), isFirstLaunch: Bool = false) -> MacStore {
        storage.defaults.set(!isFirstLaunch, forKey: "knowsControls")
        let store = storage.makeStore()
        let view = MacsView(store: store, startMac: startMac, makeSession: { [storage] mac, password, _ in
            let session = RemoteSession(
                mac: mac, password: password, pictures: storage.pictures, defaults: storage.defaults
            ) {
                let client = FakeClient($0)
                self.clients.append(client)
                return client
            }
            self.sessions.append(session)
            return session
        }, browser: browser, quickConnect: quickConnect, owner: DeviceOwner(canConfirm: { true }, confirm: {
            self.confirmations.append($0)
            return self.isConfirmed
        }))
        screen = Screen(view.environment(\.scenePhase, phase))
        return store
    }

    func testNoMacsAndANewMac() {
        _ = show()
        XCTAssertTrue(browser.isBrowsing)
        screen.waitFor("No Macs")
        screen.press("Add Mac")
        waitUntil { screen.views(UITextField.self).count == 5 }
    }

    func testDemoMac() {
        _ = show()
        screen.press("Try the Demo Mac")
        screen.waitFor("Mac screen")
        XCTAssertEqual(sessions.count, 0, "The demo needs no saved Mac")
    }

    func testTheFirstLaunchShowsTheDemo() {
        _ = show(isFirstLaunch: true)
        screen.waitFor("Welcome to Dolce")
        XCTAssertFalse(browser.isBrowsing, "The request for the local network must wait")
        XCTAssertTrue(storage.defaults.bool(forKey: "knowsControls"))
        screen.press("Start")
        screen.press("End Practice")
        screen.waitFor("No Macs")
        waitUntil { browser.isBrowsing }
    }

    func testAFirstLaunchFromAWidgetOpensTheMac() throws {
        let mac = try save("Studio")
        _ = show(startMac: .constant(mac.id), isFirstLaunch: true)
        waitUntil { clients.count == 1 }
        XCTAssertFalse(storage.defaults.bool(forKey: "knowsControls"), "The next launch shows the demo")
    }

    func testScenePhases() {
        browser.start()
        _ = show(.background)
        XCTAssertFalse(browser.isBrowsing)
        screen.close()
        _ = show(.inactive)
        XCTAssertFalse(browser.isBrowsing)
    }

    func testNearbyMacsAreInTheForm() {
        _ = show()
        screen.waitFor("Looking for Macs on your network")
        browser.show([.service(name: "Nearby", type: "_rfb._tcp", domain: "local.", interface: nil)])
        screen.waitFor("Dolce found a Mac on your network. Add it to connect.")
        screen.press("Add Mac")
        screen.press("Nearby")
        screen.waitFor("Log in as you do on the Mac.")
    }

    func testSearch() throws {
        for name in ["Studio", "Laptop", "Mini", "Office"] { _ = try save(name) }
        _ = show()
        screen.waitFor("Connect to Studio")
        let field = screen.views(UITextField.self)[0]
        field.becomeFirstResponder()
        screen.layOut()
        field.insertText("mini")
        waitUntil { !screen.shows("Connect to Studio") }
        XCTAssertTrue(screen.shows("Connect to Mini"))
        field.insertText("x")
        waitUntil { !screen.shows("Connect to Mini") }
        XCTAssertFalse(screen.shows("No Macs"))
        screen.press("Clear Search")
        screen.waitFor("Connect to Office")
    }

    func testConnectAndRepair() throws {
        _ = try save("Studio")
        _ = show()
        screen.press("Connect to Studio")
        waitUntil { clients.count == 1 }
        clients[0].request.onEvent(.ended(RFBError.timedOut))
        screen.press("Edit Mac")
        screen.waitFor("Log in as you do on the Mac.")
        screen.press("Connect")
        waitUntil { clients.count == 2 }
        screen.press("Cancel")
        screen.waitFor("Connect to Studio")
    }

    func testQuickConnectOpensTheMacAndReplacesTheSession() throws {
        let (first, second) = (try save("Studio"), try save("Mini"))
        quickConnect.request(first.id)
        _ = show()
        waitUntil { clients.count == 1 }
        XCTAssertEqual(sessions.last?.mac, first)
        XCTAssertNil(quickConnect.requested)
        quickConnect.request(first.id)
        screen.layOut()
        XCTAssertEqual(sessions.count, 1, "The session of this Mac is already open")
        quickConnect.request(second.id)
        waitUntil { clients.count == 2 }
        XCTAssertEqual(sessions.last?.mac, second)
        XCTAssertEqual(clients[0].stops, 1)
        quickConnect.request(UUID())
        waitUntil { quickConnect.requested == nil }
        XCTAssertEqual(sessions.count, 2)
    }

    func testANewWindowOpensItsMacOneTime() throws {
        let mac = try save("Studio")
        var start: UUID? = mac.id
        _ = show(startMac: Binding { start } set: { start = $0 })
        waitUntil { clients.count == 1 }
        XCTAssertNil(start)
    }

    func testAnotherWindowKeepsItsMac() throws {
        let mac = try save("Studio")
        let other = RemoteSession(mac: mac, password: "", pictures: storage.pictures, defaults: storage.defaults)
        OpenSessions.shared.begin(other)
        quickConnect.request(QuickConnect.link(to: mac.id))
        _ = show()
        screen.layOut()
        if UIApplication.shared.supportsMultipleScenes { XCTAssertEqual(sessions.count, 0) }
        XCTAssertNil(quickConnect.requested)
        OpenSessions.shared.end(other)
    }

    func testTheOwnerConfirmsBeforeAConnectionAndAnEdit() throws {
        _ = try save("Studio")
        let store = show()
        store.requiresOwner = true
        isConfirmed = false
        screen.press("Connect to Studio")
        waitUntil { confirmations == ["Connect to Studio"] }
        screen.pressInContextMenu("Edit")
        waitUntil { confirmations.count == 2 }
        screen.layOut()
        XCTAssertEqual(sessions.count, 0)
        XCTAssertFalse(screen.shows("Log in as you do on the Mac."))
        isConfirmed = true
        screen.press("Connect to Studio")
        waitUntil { clients.count == 1 }
    }

    func testAMissingPasswordOpensTheEditor() throws {
        _ = try save("Studio", password: nil)
        _ = show()
        screen.press("Connect to Studio")
        screen.waitFor("Log in as you do on the Mac.")
        XCTAssertEqual(sessions.count, 0)
    }

    func testEditAndDelete() throws {
        _ = try save("Studio")
        let store = show()
        screen.waitFor("Options for Studio")
        screen.pressInContextMenu("Edit")
        screen.press("Save")
        waitUntil { !screen.shows("Save") }
        screen.pressInContextMenu("Edit")
        screen.press("Delete Mac")
        screen.answerAlert("Delete Studio?", "Delete")
        XCTAssertEqual(store.macs, [])
        screen.waitFor("No Macs")
    }

    func testDeleteFromTheContextMenu() throws {
        _ = try save("Studio")
        let store = show()
        screen.waitFor("Connect to Studio")
        screen.pressInContextMenu("Delete")
        screen.answerAlert("Delete Studio?", "Delete")
        XCTAssertEqual(store.macs, [])
    }

    func testFailedDelete() throws {
        let mac = try save("Studio")
        let store = show()
        screen.waitFor("Connect to Studio")
        storage.vault.failure = RFBError.timedOut
        screen.pressInContextMenu("Delete")
        screen.answerAlert("Delete Studio?", "Delete")
        XCTAssertEqual(store.macs, [mac])
    }

    func testFailureAlert() {
        screen = Screen(MacsView(store: storage.makeStore(), browser: browser, failure: "Keychain"))
        screen.answerAlert("Cannot Delete", "OK")
        screen.waitFor("No Macs")
    }

    func testEditFromTheContextMenu() throws {
        _ = try save("Studio")
        _ = show()
        screen.waitFor("Connect to Studio")
        screen.pressInContextMenu("Edit")
        screen.waitFor("Log in as you do on the Mac.")
    }

    func testUnreadableList() {
        storage.defaults.set(Data([1]), forKey: "savedMacs")
        let store = show()
        XCTAssertFalse(screen.shows("Add Mac"))
        screen.press("Delete List")
        screen.answerAlert("Delete the list of saved Macs?", "Delete List")
        XCTAssertFalse(store.isUnreadable)
        screen.waitFor("No Macs")
    }

    func testUnreadableListThatStays() {
        storage.defaults.set(Data([1]), forKey: "savedMacs")
        storage.vault.failure = RFBError.timedOut
        let store = show()
        screen.press("Delete List")
        screen.answerAlert("Delete the list of saved Macs?", "Delete List")
        XCTAssertTrue(store.isUnreadable)
    }

    func testDefaultSession() throws {
        let mac = try save("Studio")
        let store = storage.makeStore()
        let session = MacsView(store: store).makeSession(mac, "secret", store)
        XCTAssertEqual(session.mac, mac)
    }
}
