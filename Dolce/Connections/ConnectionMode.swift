import Foundation

enum ConnectionMode: CaseIterable, Identifiable {
    case standard, highPerformance

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .standard: "Standard"
        case .highPerformance: "High Performance"
        }
    }

    var symbolName: String {
        switch self {
        case .standard: "photo"
        case .highPerformance: "bolt.fill"
        }
    }

    var summary: LocalizedStringResource {
        switch self {
        case .standard: "Exact picture. The Mac screen stays on."
        case .highPerformance: "Smooth video and sound. The Mac screen goes blank."
        }
    }

    var details: LocalizedStringResource {
        switch self {
        case .standard:
            "Only the login is encrypted. On other networks, use a VPN."
        case .highPerformance:
            "The login, screen, sound and input are encrypted. The Mac must have Apple silicon."
        }
    }
}

extension SavedMac {
    var mode: ConnectionMode { usesHighPerformance ? .highPerformance : .standard }
}
