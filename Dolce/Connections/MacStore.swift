import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class MacStore {
    private nonisolated static let key = "savedMacs"
    private static let log = Logger(subsystem: "dolce", category: "macs")
    let pictures: MacPictures
    let vault: PasswordVault
    let defaults: UserDefaults
    private(set) var macs: [SavedMac] = []
    private(set) var isUnreadable = false
    var letterLayout: LetterLayout { didSet { letterLayout.save(in: defaults) } }
    var requiresOwner: Bool {
        didSet { defaults.set(requiresOwner, forKey: "requiresOwner") }
    }
    var syncsWithCloud: Bool {
        didSet {
            defaults.set(syncsWithCloud, forKey: "syncsWithCloud")
            syncWithCloud()
        }
    }
    private let cloud: CloudMacs

    init(
        defaults: UserDefaults = .standard, vault: PasswordVault = PasswordVault(Keychain()),
        pictures: MacPictures = MacPictures(), cloud: any CloudStore = NSUbiquitousKeyValueStore.default
    ) {
        self.defaults = defaults
        self.vault = vault
        self.pictures = pictures
        self.cloud = CloudMacs(store: cloud)
        letterLayout = .saved(in: defaults)
        requiresOwner = defaults.bool(forKey: "requiresOwner")
        syncsWithCloud = defaults.bool(forKey: "syncsWithCloud")
        do {
            macs = try Self.savedMacs(in: defaults)
        } catch {
            isUnreadable = true
        }
    }

    nonisolated static func savedMacs(in defaults: UserDefaults) throws -> [SavedMac] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return try JSONDecoder().decode([SavedMac].self, from: data)
    }

    func deleteUnreadableList() throws {
        try vault.deleteAll()
        try pictures.deleteAll()
        defaults.removeObject(forKey: Self.key)
        isUnreadable = false
    }

    func save(_ mac: SavedMac, password: String) throws {
        if macs.first(where: { $0.id == mac.id })?.address != mac.address { MacIdentity.forget(mac.id, in: defaults) }
        var updated = macs
        if let index = updated.firstIndex(where: { $0.id == mac.id }) { updated[index] = mac } else { updated.append(mac) }
        let data = try JSONEncoder().encode(updated)
        try vault.save(password, mac.id)
        commit(updated, data)
        if syncsWithCloud { try cloud.save(mac) }
    }

    func delete(id: SavedMac.ID) throws {
        let updated = macs.filter { $0.id != id }
        let data = try JSONEncoder().encode(updated)
        try vault.delete(id)
        try pictures.delete(for: id)
        MacIdentity.forget(id, in: defaults)
        commit(updated, data)
        if syncsWithCloud { cloud.delete(id) }
    }

    /// Two devices can add the same Mac. All devices keep the entry with the lowest ID.
    func syncWithCloud() {
        guard syncsWithCloud, !isUnreadable else { return }
        let content = cloud.read()
        var merged = macs.filter { !content.deleted.contains($0.id) }
        for mac in content.macs {
            if let index = merged.firstIndex(where: { $0.id == mac.id }) { merged[index] = mac } else { merged.append(mac) }
        }
        do {
            var kept: [SavedMac] = []
            for mac in merged {
                let twin = merged.filter { $0.isSameMac(as: mac) }.min { $0.id.uuidString < $1.id.uuidString } ?? mac
                if twin.id == mac.id {
                    kept.append(mac)
                } else if vault.password(twin.id) == nil, let password = vault.password(mac.id) {
                    try vault.save(password, twin.id)
                }
            }
            for mac in macs where !kept.contains(where: { $0.id == mac.id }) {
                try vault.delete(mac.id)
                try pictures.delete(for: mac.id)
                MacIdentity.forget(mac.id, in: defaults)
            }
            if kept != macs { commit(kept, try JSONEncoder().encode(kept)) }
            for mac in kept where !content.macs.contains(mac) { try cloud.save(mac) }
        } catch {
            Self.log.error("Cannot sync the Macs: \(error.localizedDescription)")
        }
    }

    private func commit(_ updated: [SavedMac], _ data: Data) {
        macs = updated
        defaults.set(data, forKey: Self.key)
    }
}
