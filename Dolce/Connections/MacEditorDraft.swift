import Foundation

extension MacEditor {
    struct Draft: Identifiable {
        let id: UUID
        var name = ""
        var host = ""
        var port = String(SavedMac.Address.standardPort)
        var username = ""
        var password = ""
        var mode = ConnectionMode.standard
        var discovered: SavedMac.Address?
        var connectsAfterSaving = true

        init(address: SavedMac.Address? = nil) {
            id = UUID()
            discovered = address
            name = address?.displayName ?? ""
        }

        init(mac: SavedMac, password: String, connectsAfterSaving: Bool) {
            id = mac.id
            name = mac.name
            username = mac.username
            mode = mac.mode
            self.password = password
            self.connectsAfterSaving = connectsAfterSaving
            switch mac.address {
            case .bonjour: discovered = mac.address
            case .host(let host, let port):
                self.host = host
                self.port = String(port)
            }
        }

        var mac: SavedMac? {
            let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
            let address: SavedMac.Address
            if let discovered {
                address = discovered
            } else if !host.isEmpty, let number = try? Int(port, format: .number),
                      let port = UInt16(exactly: number), port > 0 {
                address = .host(host, port: port)
            } else {
                return nil
            }
            guard !username.isEmpty, !password.isEmpty else { return nil }
            return SavedMac(
                id: id, name: name.isEmpty ? address.displayName : name, address: address, username: username,
                usesHighPerformance: mode == .highPerformance
            )
        }
    }
}
