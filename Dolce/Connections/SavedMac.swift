import Foundation
import Network

struct SavedMac: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var address: Address
    var username: String
    private var highPerformance: Bool?
    /// With this port, Standard mode goes through SSH.
    var sshPort: UInt16?

    var usesHighPerformance: Bool {
        get { highPerformance ?? true }
        set { highPerformance = newValue }
    }

    var sshEndpoint: NWEndpoint? { sshPort.map(address.sshEndpoint) }

    func isSameMac(as other: SavedMac) -> Bool {
        address == other.address && username == other.username && usesHighPerformance == other.usesHighPerformance
            && sshPort == other.sshPort
    }

    init(id: UUID, name: String, address: Address, username: String, usesHighPerformance: Bool, sshPort: UInt16? = nil) {
        self.id = id
        self.name = name
        self.address = address
        self.username = username
        highPerformance = usesHighPerformance
        self.sshPort = sshPort
    }
}
