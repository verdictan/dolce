import Foundation
import Security

enum PasswordVault {
    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            SecCopyErrorMessageString(status, nil) as String? ?? String(localized: "Keychain error \(String(status))")
        }
    }

    static func save(_ password: String, for id: UUID) throws {
        let values: [CFString: Any] = [
            kSecValueData: Data(password.utf8),
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(id) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(id).merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func password(for id: UUID) -> String? {
        var item = query(id)
        item[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess else { return nil }
        return (result as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    static func delete(for id: UUID) throws { try delete(query(id)) }

    static func deleteAll() throws { try delete(allPasswords) }

    private static func delete(_ query: [CFString: Any]) throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    private static var allPasswords: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "dolce.screen-sharing"]
    }

    private static func query(_ id: UUID) -> [CFString: Any] {
        allPasswords.merging([kSecAttrAccount: id.uuidString]) { $1 }
    }
}
