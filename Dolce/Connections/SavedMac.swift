import Foundation

struct SavedMac: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var address: Address
    var username: String
    private var highPerformance: Bool?

    var usesHighPerformance: Bool {
        get { highPerformance ?? true }
        set { highPerformance = newValue }
    }

    func matches(_ search: String) -> Bool {
        search.isEmpty || name.localizedStandardContains(search) || address.displayName.localizedStandardContains(search)
    }

    func isSameMac(as other: SavedMac) -> Bool {
        address == other.address && username == other.username && usesHighPerformance == other.usesHighPerformance
    }

    init(id: UUID, name: String, address: Address, username: String, usesHighPerformance: Bool) {
        self.id = id
        self.name = name
        self.address = address
        self.username = username
        highPerformance = usesHighPerformance
    }
}
