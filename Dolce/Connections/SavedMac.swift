import Foundation
import Network

struct SavedMac: Codable, Identifiable, Hashable {
    enum Address: Codable, Hashable {
        case bonjour(name: String, type: String, domain: String)
        case host(String, port: UInt16)

        static let standardPort: UInt16 = 5900

        var endpoint: NWEndpoint {
            switch self {
            case .bonjour(let name, let type, let domain):
                .service(name: name, type: type, domain: domain, interface: nil)
            case .host(let host, let port):
                .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(integerLiteral: port))
            }
        }

        var summary: String {
            switch self {
            case .bonjour: String(localized: "Local network")
            case .host(let host, let port): port == Self.standardPort ? host : "\(host), port \(port)"
            }
        }
    }

    var id: UUID
    var name: String
    var address: Address
    var username: String
    private var highPerformance: Bool?

    var usesHighPerformance: Bool {
        get { highPerformance == true }
        set { highPerformance = newValue }
    }

    init(id: UUID, name: String, address: Address, username: String, usesHighPerformance: Bool) {
        self.id = id
        self.name = name
        self.address = address
        self.username = username
        highPerformance = usesHighPerformance
    }
}
