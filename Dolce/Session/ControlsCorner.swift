import SwiftUI

enum ControlsCorner: String {
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    init(isTop: Bool, isLeading: Bool) {
        self = switch (isTop, isLeading) {
        case (true, true): .topLeading
        case (true, false): .topTrailing
        case (false, true): .bottomLeading
        case (false, false): .bottomTrailing
        }
    }

    var isTop: Bool { self == .topLeading || self == .topTrailing }
    var isLeading: Bool { self == .topLeading || self == .bottomLeading }

    var alignment: Alignment {
        Alignment(horizontal: isLeading ? .leading : .trailing, vertical: isTop ? .top : .bottom)
    }

    var next: Self {
        switch self {
        case .bottomTrailing: .bottomLeading
        case .bottomLeading: .topLeading
        case .topLeading: .topTrailing
        case .topTrailing: .bottomTrailing
        }
    }
}
