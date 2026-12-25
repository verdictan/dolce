import SwiftUI
import XCTest
@testable import Dolce

@MainActor
final class CloudSyncTests: XCTestCase {
    private let (phone, pad) = (Storage(), Storage())
    private let cloud = FakeCloud()

    override func tearDown() async throws { [phone, pad].forEach { $0.delete() } }

    private func store(_ storage: Storage, syncs: Bool = true) -> MacStore {
        let vault = storage.makeStore().vault
        let store = MacStore(defaults: storage.defaults, vault: vault, pictures: storage.pictures, cloud: cloud)
        if syncs { store.syncsWithCloud = true }
        return store
    }

    private func mac(_ name: String, id: UUID = UUID()) -> SavedMac {
        SavedMac(id: id, name: name, address: .host(name, port: 5900), username: "ada", usesHighPerformance: true)
    }

    func testNothingLeavesTheDeviceBeforeThePersonAsks() throws {
        let store = store(phone, syncs: false)
        try store.save(mac("a"), password: "x")
        try store.delete(id: store.macs[0].id)
        store.syncWithCloud()
        XCTAssertTrue(cloud.dictionaryRepresentation.isEmpty)
    }

    func testSaveChangeAndDeleteGoToTheOtherDevice() throws {
        let first = store(phone, syncs: false)
        var studio = mac("studio")
        try first.save(studio, password: "secret")
        first.syncsWithCloud = true
        let second = store(pad)
        XCTAssertEqual(second.macs, [studio])
        XCTAssertNil(second.vault.password(studio.id))
        XCTAssertFalse(cloud.dictionaryRepresentation.values.contains { value in
            (value as? Data).map { String(decoding: $0, as: UTF8.self).contains("secret") } ?? false
        })

        studio.name = "Desk"
        try second.save(studio, password: "other")
        first.syncWithCloud()
        XCTAssertEqual(first.macs, [studio])
        XCTAssertEqual(first.vault.password(studio.id), "secret")

        try first.delete(id: studio.id)
        second.syncWithCloud()
        XCTAssertEqual(second.macs, [])
        XCTAssertNil(second.vault.password(studio.id))
        XCTAssertEqual(store(pad).macs, [])
    }

    func testAnEmptyCloudDeletesNothing() throws {
        let first = store(phone)
        try first.save(mac("a"), password: "x")
        cloud.dictionaryRepresentation.keys.forEach(cloud.removeObject)
        first.syncWithCloud()
        XCTAssertEqual(first.macs.map(\.name), ["a"])
        XCTAssertEqual(cloud.dictionaryRepresentation.count, 1)
    }

    func testTheSameMacOnTwoDevicesBecomesOne() throws {
        let ids = [UUID(), UUID()].sorted { $0.uuidString < $1.uuidString }
        let (first, second) = (store(phone, syncs: false), store(pad, syncs: false))
        try first.save(mac("a", id: ids[1]), password: "phone")
        try second.save(mac("a", id: ids[0]), password: "pad")
        first.syncsWithCloud = true
        second.syncsWithCloud = true
        first.syncWithCloud()
        second.syncWithCloud()
        XCTAssertEqual(first.macs.map(\.id), [ids[0]])
        XCTAssertEqual(second.macs.map(\.id), [ids[0]])
        XCTAssertEqual(first.vault.password(ids[0]), "phone")
        XCTAssertNil(first.vault.password(ids[1]))
        XCTAssertEqual(second.vault.password(ids[0]), "pad")
    }
}

@MainActor
final class SettingsViewTests: XCTestCase {
    private let storage = Storage()
    private var screen: Screen!
    private var isConfirmed = false
    private var requests = 0

    override func tearDown() async throws {
        screen?.close()
        storage.delete()
    }

    func testOnlyTheOwnerChangesTheProtection() {
        let store = storage.makeStore()
        screen = Screen(SettingsView(store: store, owner: DeviceOwner(canConfirm: { true }, confirm: { _ in
            self.requests += 1
            return self.isConfirmed
        })))
        screen.press("Require Face ID or Passcode")
        waitUntil { requests == 1 }
        XCTAssertFalse(store.requiresOwner)
        isConfirmed = true
        screen.press("Require Face ID or Passcode")
        waitUntil { store.requiresOwner }
        XCTAssertTrue(storage.makeStore().requiresOwner)
    }

    func testCloudToggle() {
        let store = storage.makeStore()
        screen = Screen(SettingsView(store: store))
        screen.press("Sync Macs with iCloud")
        XCTAssertTrue(store.syncsWithCloud)
    }
}

@MainActor
final class QuickConnectTests: XCTestCase {
    func testIconActions() {
        let macs = (1...5).map {
            SavedMac(id: UUID(), name: "\($0)", address: .host("a", port: 1), username: "a", usesHighPerformance: true)
        }
        let actions = QuickConnect.iconActions(for: macs)
        XCTAssertEqual(actions.map(\.localizedTitle), ["1", "2", "3", "4"])
        let quickConnect = QuickConnect()
        quickConnect.request(actions[1])
        XCTAssertEqual(quickConnect.take(), macs[1].id)
        XCTAssertNil(quickConnect.take())
    }

    func testLinks() {
        let (quickConnect, id) = (QuickConnect(), UUID())
        quickConnect.request(URL(string: "https://connect/\(id)")!)
        XCTAssertNil(quickConnect.requested)
        quickConnect.request(QuickConnect.link(to: id))
        XCTAssertEqual(quickConnect.take(), id)
    }

    func testOfferedMacs() {
        let storage = Storage()
        defer { storage.delete() }
        let offered = OfferedMacs(defaults: storage.defaults)
        XCTAssertEqual(offered.read(), [])
        let macs = [OfferedMac(id: UUID(), name: "Studio")]
        offered.write(macs)
        XCTAssertEqual(offered.read(), macs)
    }

    func testIntent() async throws {
        let mac = OfferedMac(id: UUID(), name: "a")
        _ = try await ConnectToMac(mac: MacEntity(mac)).perform()
        XCTAssertEqual(QuickConnect.shared.take(), mac.id)
    }
}

final class RatingRequestTests: XCTestCase {
    func testOneRequestForEachVersionAfterGoodSessions() {
        let name = "dolce.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.deleteSuite(named: name) }
        let request = RatingRequest(defaults: defaults, version: "1.1")
        for _ in 0..<2 { request.countSession() }
        XCTAssertFalse(request.take())
        request.countSession()
        XCTAssertTrue(request.take())
        for _ in 0..<3 { request.countSession() }
        XCTAssertFalse(request.take())
        XCTAssertTrue(RatingRequest(defaults: defaults, version: "1.2").take())
    }
}
