import Foundation

enum MacPage: Identifiable {
    enum ID: Hashable {
        case saved(UUID)
        case nearby(SavedMac.Address)
    }

    case saved(SavedMac)
    case nearby(SavedMac.Address)

    var id: ID {
        switch self {
        case .saved(let mac): .saved(mac.id)
        case .nearby(let address): .nearby(address)
        }
    }

    var name: String {
        switch self {
        case .saved(let mac): mac.name
        case .nearby(let address): address.displayName
        }
    }
}
