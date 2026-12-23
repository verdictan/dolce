import Foundation
import Observation

@MainActor
@Observable
final class MacStore {
    private static let key = "savedMacs"
    let pictures: MacPictures
    let vault: PasswordVault
    let defaults: UserDefaults
    private(set) var macs: [SavedMac] = []
    private(set) var isUnreadable = false

    init(
        defaults: UserDefaults = .standard, vault: PasswordVault = PasswordVault(Keychain()),
        pictures: MacPictures = MacPictures()
    ) {
        self.defaults = defaults
        self.vault = vault
        self.pictures = pictures
        guard let data = defaults.data(forKey: Self.key) else { return }
        do {
            macs = try JSONDecoder().decode([SavedMac].self, from: data)
        } catch {
            isUnreadable = true
        }
    }

    func deleteUnreadableList() throws {
        try vault.deleteAll()
        try pictures.deleteAll()
        defaults.removeObject(forKey: Self.key)
        isUnreadable = false
    }

    func save(_ mac: SavedMac, password: String) throws {
        var updated = macs
        if let index = updated.firstIndex(where: { $0.id == mac.id }) { updated[index] = mac } else { updated.append(mac) }
        let data = try JSONEncoder().encode(updated)
        try vault.save(password, mac.id)
        commit(updated, data)
    }

    func delete(id: SavedMac.ID) throws {
        let updated = macs.filter { $0.id != id }
        let data = try JSONEncoder().encode(updated)
        try vault.delete(id)
        try pictures.delete(for: id)
        commit(updated, data)
    }

    private func commit(_ updated: [SavedMac], _ data: Data) {
        macs = updated
        defaults.set(data, forKey: Self.key)
    }
}
