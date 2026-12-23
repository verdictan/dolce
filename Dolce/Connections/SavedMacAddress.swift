import Foundation
import Network

extension SavedMac {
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
            case .host(let host, let port): port == Self.standardPort ? host : String(localized: "\(host), port \(String(port))")
            }
        }

        var displayName: String {
            switch self {
            case .bonjour(let name, _, _): name
            case .host(let host, _): host
            }
        }
    }
}
