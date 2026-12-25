import Network
import XCTest
@testable import Dolce

final class SavedMacTests: XCTestCase {
    private let bonjour = SavedMac.Address.bonjour(name: "Studio", type: "_rfb._tcp", domain: "local.")
    private let host = SavedMac.Address.host("mac.example", port: 5900)

    private func makeMac(_ address: SavedMac.Address, usesHighPerformance: Bool = true) -> SavedMac {
        SavedMac(id: UUID(), name: "My Mac", address: address, username: "ada", usesHighPerformance: usesHighPerformance)
    }

    func testAddresses() {
        XCTAssertEqual(bonjour.endpoint, .service(name: "Studio", type: "_rfb._tcp", domain: "local.", interface: nil))
        XCTAssertEqual(host.endpoint, .hostPort(host: "mac.example", port: 5900))
        XCTAssertEqual([bonjour.displayName, host.displayName], ["Studio", "mac.example"])
        XCTAssertEqual([bonjour.summary, host.summary], ["Local network", "mac.example"])
        XCTAssertEqual(SavedMac.Address.host("a", port: 12_345).summary, "a, port 12345")
    }

    func testAnOldEntryUsesHighPerformance() throws {
        var mac = makeMac(host, usesHighPerformance: false)
        XCTAssertFalse(mac.usesHighPerformance)
        XCTAssertEqual(try JSONDecoder().decode(SavedMac.self, from: try JSONEncoder().encode(mac)), mac)
        var values = try XCTUnwrap(try JSONSerialization.jsonObject(with: try JSONEncoder().encode(mac)) as? [String: Any])
        values["highPerformance"] = nil
        let old = try JSONDecoder().decode(SavedMac.self, from: try JSONSerialization.data(withJSONObject: values))
        XCTAssertTrue(old.usesHighPerformance)
        mac.usesHighPerformance = true
        XCTAssertTrue(mac.usesHighPerformance)
    }

    func testPages() {
        let mac = makeMac(host)
        XCTAssertEqual(MacPage.saved(mac).id, .saved(mac.id))
        XCTAssertEqual(MacPage.saved(mac).name, "My Mac")
        XCTAssertEqual(MacPage.nearby(bonjour).id, .nearby(bonjour))
        XCTAssertEqual(MacPage.nearby(bonjour).name, "Studio")
    }

    func testNewDraft() throws {
        var draft = MacEditor.Draft()
        XCTAssertEqual(draft.title, "Add Mac")
        XCTAssertFalse(draft.isSaved)
        XCTAssertNil(draft.mac)
        (draft.host, draft.username, draft.password) = (" 10.0.0.2\n", "ada", "secret")
        let mac = try XCTUnwrap(draft.mac)
        XCTAssertEqual(mac.address, .host("10.0.0.2", port: 5900))
        XCTAssertEqual(mac.name, "10.0.0.2")
        XCTAssertEqual(mac.id, draft.id)
        for port in ["", "x", "0", "65536", "-1"] {
            draft.port = port
            XCTAssertNil(draft.mac, port)
        }
        draft.port = "5901"
        draft.password = ""
        XCTAssertNil(draft.mac)
    }

    func testDraftOfADiscoveredMac() {
        var draft = MacEditor.Draft(address: bonjour)
        XCTAssertEqual(draft.title, "Studio")
        draft.name = ""
        XCTAssertEqual(draft.title, "Studio")
        (draft.username, draft.password, draft.usesHighPerformance) = ("ada", "x", false)
        XCTAssertEqual(draft.mac?.address, bonjour)
        XCTAssertEqual(draft.mac?.usesHighPerformance, false)
    }

    func testDraftOfASavedMac() {
        for address in [bonjour, .host("a", port: 7)] {
            let mac = makeMac(address, usesHighPerformance: false)
            let draft = MacEditor.Draft(mac: mac, password: "x", connectsAfterSaving: false)
            XCTAssertTrue(draft.isSaved)
            XCTAssertFalse(draft.connectsAfterSaving)
            XCTAssertEqual(draft.mac, mac)
        }
    }

    func testAnEncryptedMac() throws {
        var draft = MacEditor.Draft()
        (draft.host, draft.username, draft.password, draft.usesSSH) = ("10.0.0.2", "ada", "secret", true)
        let mac = try XCTUnwrap(draft.mac)
        XCTAssertEqual(mac.sshEndpoint, .hostPort(host: "10.0.0.2", port: 22))
        XCTAssertEqual(MacEditor.Draft(mac: mac, password: "x", connectsAfterSaving: false).mac, mac)
        draft.sshPort = "0"
        XCTAssertNil(draft.mac)
        draft.usesSSH = false
        let plain = try XCTUnwrap(draft.mac)
        XCTAssertNil(plain.sshEndpoint)
        XCTAssertFalse(plain.isSameMac(as: mac))
        XCTAssertEqual(bonjour.sshEndpoint(port: 22), .service(name: "Studio", type: "_ssh._tcp", domain: "local.", interface: nil))
    }

    @MainActor
    func testANewAddressForgetsTheIdentity() throws {
        let storage = Storage()
        defer { storage.delete() }
        var mac = makeMac(.host("a", port: 5900), usesHighPerformance: false)
        let store = storage.makeStore()
        try store.save(mac, password: "x")
        let identity = MacIdentity(key: "ssh-ed25519 AAAA")
        identity.save(for: mac.id, in: storage.defaults)
        try store.save(mac, password: "y")
        XCTAssertEqual(MacIdentity.saved(for: mac.id, in: storage.defaults), identity)
        mac.address = .host("b", port: 5900)
        try store.save(mac, password: "y")
        XCTAssertNil(MacIdentity.saved(for: mac.id, in: storage.defaults))
    }
}
