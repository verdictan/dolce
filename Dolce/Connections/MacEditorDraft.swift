import Foundation

extension MacEditor {
    struct Draft: Identifiable, Equatable {
        let id: UUID
        var name = ""
        var host = ""
        var port = String(SavedMac.Address.standardPort)
        var username = ""
        var password = ""
        var usesHighPerformance = true
        var discovered: SavedMac.Address?
        var connectsAfterSaving = true
        private(set) var isSaved = false

        init() { id = UUID() }

        /// Without an address, the person types one.
        mutating func choose(_ address: SavedMac.Address?) {
            if name == discovered?.displayName { name = "" }
            discovered = address
            if name.isEmpty { name = address?.displayName ?? "" }
            if address != nil { host = "" }
        }

        var suggestedName: String? {
            let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
            return discovered?.displayName ?? (host.isEmpty ? nil : host)
        }

        init(mac: SavedMac, password: String, connectsAfterSaving: Bool) {
            id = mac.id
            name = mac.name
            username = mac.username
            usesHighPerformance = mac.usesHighPerformance
            isSaved = true
            self.password = password
            self.connectsAfterSaving = connectsAfterSaving
            switch mac.address {
            case .bonjour: discovered = mac.address
            case .host(let host, let port):
                self.host = host
                self.port = String(port)
            }
        }

        var title: String {
            if !name.isEmpty { return name }
            return discovered?.displayName ?? String(localized: "Add Mac")
        }

        private var portNumber: UInt16? {
            guard let number = try? Int(port, format: .number), let port = UInt16(exactly: number), port > 0 else { return nil }
            return port
        }

        var isPortValid: Bool { portNumber != nil }

        var mac: SavedMac? {
            let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
            let address: SavedMac.Address
            if let discovered {
                address = discovered
            } else if !host.isEmpty, let portNumber {
                address = .host(host, port: portNumber)
            } else {
                return nil
            }
            guard !username.isEmpty, !password.isEmpty else { return nil }
            return SavedMac(
                id: id, name: name.isEmpty ? address.displayName : name, address: address, username: username,
                usesHighPerformance: usesHighPerformance
            )
        }
    }
}
