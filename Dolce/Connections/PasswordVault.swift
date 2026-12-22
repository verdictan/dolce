import Foundation
import Security

enum PasswordVault {
    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
        }
    }

    static func save(_ password: String, for id: UUID) throws {
        delete(for: id)
        var item = query(id)
        item[kSecValueData] = Data(password.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func password(for id: UUID) -> String? {
        var item = query(id)
        item[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess else { return nil }
        return (result as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    static func delete(for id: UUID) {
        SecItemDelete(query(id) as CFDictionary)
    }

    private static func query(_ id: UUID) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "dolce.screen-sharing",
            kSecAttrAccount: id.uuidString,
        ]
    }
}
