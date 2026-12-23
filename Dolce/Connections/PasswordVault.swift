import Foundation
import Security

struct PasswordVault {
    var save: (_ password: String, _ id: UUID) throws -> Void
    var password: (_ id: UUID) -> String?
    var delete: (_ id: UUID) throws -> Void
    var deleteAll: () throws -> Void
}

extension PasswordVault {
    init(_ keychain: Keychain) {
        self.init(
            save: keychain.save, password: keychain.password, delete: keychain.delete, deleteAll: keychain.deleteAll
        )
    }
}

struct Keychain {
    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { SecCopyErrorMessageString(status, nil) as String? }
    }

    var service = "dolce.screen-sharing"

    func save(_ password: String, for id: UUID) throws {
        let values: [CFString: Any] = [
            kSecValueData: Data(password.utf8),
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(id) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(id)
            item[kSecValueData] = Data(password.utf8)
            item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func password(for id: UUID) -> String? {
        var item = query(id)
        item[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess else { return nil }
        return (result as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    func delete(for id: UUID) throws { try delete(query(id)) }

    func deleteAll() throws { try delete(allPasswords) }

    private func delete(_ query: [CFString: Any]) throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    private var allPasswords: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
    }

    private func query(_ id: UUID) -> [CFString: Any] {
        var query = allPasswords
        query[kSecAttrAccount] = id.uuidString
        return query
    }
}
