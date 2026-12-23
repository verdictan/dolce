import Foundation
import Observation

@MainActor
@Observable
final class MacStore {
    private static let key = "savedMacs"
    let pictures = MacPictures()
    private(set) var macs: [SavedMac] = []
    private(set) var isUnreadable = false

    init() {
        guard let data = UserDefaults.standard.data(forKey: Self.key) else { return }
        do {
            macs = try JSONDecoder().decode([SavedMac].self, from: data)
        } catch {
            isUnreadable = true
        }
    }

    func deleteUnreadableList() throws {
        try PasswordVault.deleteAll()
        try pictures.deleteAll()
        UserDefaults.standard.removeObject(forKey: Self.key)
        isUnreadable = false
    }

    func save(_ mac: SavedMac, password: String) throws {
        var updated = macs
        if let index = updated.firstIndex(where: { $0.id == mac.id }) { updated[index] = mac } else { updated.append(mac) }
        let data = try JSONEncoder().encode(updated)
        try PasswordVault.save(password, for: mac.id)
        commit(updated, data)
    }

    func delete(id: SavedMac.ID) throws {
        let updated = macs.filter { $0.id != id }
        let data = try JSONEncoder().encode(updated)
        try PasswordVault.delete(for: id)
        try pictures.delete(for: id)
        commit(updated, data)
    }

    private func commit(_ updated: [SavedMac], _ data: Data) {
        macs = updated
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
