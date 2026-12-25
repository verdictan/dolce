import Foundation

@MainActor
protocol CloudStore: AnyObject {
    var dictionaryRepresentation: [String: Any] { get }
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: CloudStore {}

/// The list of Macs in iCloud. It never contains a password.
@MainActor
struct CloudMacs {
    private static let macPrefix = "mac."
    private static let deletedPrefix = "deleted."

    let store: any CloudStore

    /// Reads all entries at one time.
    struct Content {
        var macs: [SavedMac]
        var deleted: Set<SavedMac.ID>
    }

    func read() -> Content {
        store.synchronize()
        let values = store.dictionaryRepresentation
        let deleted = Set(values.keys.filter { $0.hasPrefix(Self.deletedPrefix) }
            .compactMap { UUID(uuidString: String($0.dropFirst(Self.deletedPrefix.count))) })
        let macs = values.filter { $0.key.hasPrefix(Self.macPrefix) }
            .compactMap { ($0.value as? Data).flatMap { try? JSONDecoder().decode(SavedMac.self, from: $0) } }
            .filter { !deleted.contains($0.id) }
            .sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
        return Content(macs: macs, deleted: deleted)
    }

    func save(_ mac: SavedMac) throws {
        store.set(try JSONEncoder().encode(mac), forKey: Self.macPrefix + mac.id.uuidString)
    }

    /// A device that was off must see the difference between a deleted Mac and a Mac that iCloud does not have yet.
    func delete(_ id: SavedMac.ID) {
        store.removeObject(forKey: Self.macPrefix + id.uuidString)
        store.set(true, forKey: Self.deletedPrefix + id.uuidString)
    }
}
