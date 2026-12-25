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
        var usesSSH = false
        var sshPort = String(SavedMac.Address.sshPort)
        var discovered: SavedMac.Address?
        var connectsAfterSaving = true
        private(set) var isSaved = false

        init(address: SavedMac.Address? = nil) {
            id = UUID()
            discovered = address
            name = address?.displayName ?? ""
        }

        init(mac: SavedMac, password: String, connectsAfterSaving: Bool) {
            id = mac.id
            name = mac.name
            username = mac.username
            usesHighPerformance = mac.usesHighPerformance
            usesSSH = mac.sshPort != nil
            sshPort = String(mac.sshPort ?? SavedMac.Address.sshPort)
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

        private static func number(_ port: String) -> UInt16? {
            guard let number = try? Int(port, format: .number), let port = UInt16(exactly: number), port > 0 else { return nil }
            return port
        }

        private var portNumber: UInt16? { Self.number(port) }
        var isPortValid: Bool { portNumber != nil }
        var isSSHPortValid: Bool { !usesSSH || Self.number(sshPort) != nil }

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
            guard !username.isEmpty, !password.isEmpty, isSSHPortValid else { return nil }
            return SavedMac(
                id: id, name: name.isEmpty ? address.displayName : name, address: address, username: username,
                usesHighPerformance: usesHighPerformance, sshPort: usesSSH ? Self.number(sshPort) : nil
            )
        }
    }
}
