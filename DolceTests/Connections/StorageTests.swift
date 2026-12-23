import XCTest
@testable import Dolce

final class KeychainTests: XCTestCase {
    private let keychain = Keychain(service: "dolce.tests")

    override func tearDown() { try? keychain.deleteAll() }

    func testPasswords() throws {
        let (first, second) = (UUID(), UUID())
        XCTAssertNil(keychain.password(for: first))
        try keychain.save("one", for: first)
        try keychain.save("ünø", for: first)
        try keychain.save("two", for: second)
        XCTAssertEqual(keychain.password(for: first), "ünø")
        try keychain.delete(for: first)
        try keychain.delete(for: first)
        XCTAssertNil(keychain.password(for: first))
        XCTAssertEqual(PasswordVault(keychain).password(second), "two")
        try keychain.deleteAll()
        XCTAssertNil(keychain.password(for: second))
    }

    func testFailureText() {
        XCTAssertFalse(Keychain.Failure(status: errSecAuthFailed).localizedDescription.isEmpty)
        XCTAssertEqual(Keychain.Failure(status: 123_456).localizedDescription, "OSStatus 123456")
    }
}

@MainActor
final class MacStoreTests: XCTestCase {
    private let storage = Storage()
    private let mac = SavedMac(
        id: UUID(), name: "A", address: .host("a", port: 5900), username: "ada", usesHighPerformance: true
    )

    override func tearDown() async throws { storage.delete() }

    func testSaveChangeAndDelete() throws {
        let store = storage.makeStore()
        XCTAssertEqual(store.macs, [])
        try store.save(mac, password: "x")
        var changed = mac
        changed.name = "B"
        try store.save(changed, password: "y")
        XCTAssertEqual(storage.makeStore().macs, [changed])
        XCTAssertEqual(store.vault.password(mac.id), "y")
        try store.delete(id: mac.id)
        XCTAssertEqual(storage.makeStore().macs, [])
        XCTAssertNil(store.vault.password(mac.id))
    }

    func testAKeychainFailureChangesNothing() throws {
        let store = storage.makeStore()
        try store.save(mac, password: "x")
        storage.vault.failure = RFBError.timedOut
        XCTAssertThrowsError(try store.delete(id: mac.id))
        var changed = mac
        changed.name = "B"
        XCTAssertThrowsError(try store.save(changed, password: "x"))
        XCTAssertEqual(store.macs, [mac])
    }

    func testUnreadableList() throws {
        storage.defaults.set(Data([1]), forKey: "savedMacs")
        let store = storage.makeStore()
        XCTAssertTrue(store.isUnreadable)
        try store.deleteUnreadableList()
        XCTAssertFalse(store.isUnreadable)
        XCTAssertFalse(storage.makeStore().isUnreadable)
    }
}

@MainActor
final class MacPicturesTests: XCTestCase {
    private let storage = Storage()

    override func tearDown() async throws { storage.delete() }

    func testSaveLoadAndDelete() async throws {
        let id = UUID()
        await storage.pictures.load(id)
        XCTAssertNil(storage.pictures[id])
        await storage.pictures.save(makeImage(), for: id)
        let next = MacPictures(directory: storage.directory)
        await next.load(id)
        XCTAssertEqual(next[id]?.size, CGSize(width: 8, height: 4))
        XCTAssertEqual(try storage.directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        try next.delete(for: id)
        try next.delete(for: id)
        XCTAssertNil(next[id])
        try storage.pictures.deleteAll()
        XCTAssertNil(storage.pictures[id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: storage.directory.path()))
    }

    func testAnImpossibleFormat() async {
        let id = UUID()
        let pictures = MacPictures(directory: storage.directory, format: .plainText)
        await pictures.save(makeImage(), for: id)
        XCTAssertNotNil(pictures[id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: storage.directory.path()))
    }

    func testAPictureStaysInMemoryIfTheDiskFails() async throws {
        try Data().write(to: storage.directory)
        let id = UUID()
        await storage.pictures.save(makeImage(), for: id)
        XCTAssertNotNil(storage.pictures[id])
    }
}
