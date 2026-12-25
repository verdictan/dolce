import Foundation

struct OfferedMac: Codable, Equatable {
    let id: UUID
    let name: String
}

/// The names of the saved Macs. The app writes them, and Siri and the widgets read them.
struct OfferedMacs {
    private static let key = "offeredMacs"
    let defaults: UserDefaults

    static var shared: OfferedMacs {
        let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String
        return OfferedMacs(defaults: UserDefaults(suiteName: group) ?? .standard)
    }

    func read() -> [OfferedMac] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([OfferedMac].self, from: $0) } ?? []
    }

    func write(_ macs: [OfferedMac]) { defaults.set(try? JSONEncoder().encode(macs), forKey: Self.key) }
}
