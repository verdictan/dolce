import Foundation
import Observation

@MainActor
@Observable
final class MacStore {
    private static let key = "savedMacs"
    private(set) var macs: [SavedMac]

    init() {
        macs = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([SavedMac].self, from: $0) } ?? []
    }

    func save(_ mac: SavedMac, password: String) throws {
        try PasswordVault.save(password, for: mac.id)
        if let index = macs.firstIndex(where: { $0.id == mac.id }) { macs[index] = mac } else { macs.append(mac) }
        persist()
    }

    func delete(_ mac: SavedMac) {
        PasswordVault.delete(for: mac.id)
        macs.removeAll { $0.id == mac.id }
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(macs), forKey: Self.key)
    }
}
