import CryptoKit
import Foundation

/// The SSH key that proves the identity of a Mac. Dolce trusts the key of the first login.
struct MacIdentity: Equatable {
    let key: String

    /// The text that `ssh-keygen -l` shows on the Mac.
    var fingerprint: String? {
        guard let blob = key.split(separator: " ").dropFirst().first.flatMap({ Data(base64Encoded: String($0)) }) else { return nil }
        return "SHA256:" + Data(SHA256.hash(data: blob)).base64EncodedString().trimmingCharacters(in: ["="])
    }

    private static func name(_ id: SavedMac.ID) -> String { "identity.\(id)" }

    static func saved(for id: SavedMac.ID, in defaults: UserDefaults) -> Self? {
        defaults.string(forKey: name(id)).map(Self.init)
    }

    func save(for id: SavedMac.ID, in defaults: UserDefaults) { defaults.set(key, forKey: Self.name(id)) }

    static func forget(_ id: SavedMac.ID, in defaults: UserDefaults) { defaults.removeObject(forKey: name(id)) }
}
