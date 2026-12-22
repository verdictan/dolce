import UIKit

enum Keysym {
    static let backspace: UInt32 = 0xFF08
    static let tab: UInt32 = 0xFF09
    static let returnKey: UInt32 = 0xFF0D
    static let escape: UInt32 = 0xFF1B
    static let home: UInt32 = 0xFF50
    static let left: UInt32 = 0xFF51
    static let up: UInt32 = 0xFF52
    static let right: UInt32 = 0xFF53
    static let down: UInt32 = 0xFF54
    static let pageUp: UInt32 = 0xFF55
    static let pageDown: UInt32 = 0xFF56
    static let end: UInt32 = 0xFF57
    static let forwardDelete: UInt32 = 0xFFFF
    static let keypadEnter: UInt32 = 0xFF8D
    static let f1: UInt32 = 0xFFBE
    static let space: UInt32 = 0x20

    static func character(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar.value {
        case 0x0A, 0x0D: returnKey
        case 0x09: tab
        case 0x20...0x7E, 0xA0...0xFF: scalar.value
        case 0x100...: 0x0100_0000 | scalar.value
        default: nil
        }
    }

    static func needsShift(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isUppercase || "~!@#$%^&*()_+{}|:\"<>?".unicodeScalars.contains(scalar)
    }

    static func special(_ code: UIKeyboardHIDUsage) -> UInt32? {
        switch code {
        case .keyboardReturnOrEnter: returnKey
        case .keypadEnter: keypadEnter
        case .keyboardEscape: escape
        case .keyboardDeleteOrBackspace: backspace
        case .keyboardDeleteForward: forwardDelete
        case .keyboardTab: tab
        case .keyboardSpacebar: space
        case .keyboardHome: home
        case .keyboardEnd: end
        case .keyboardPageUp: pageUp
        case .keyboardPageDown: pageDown
        case .keyboardLeftArrow: left
        case .keyboardRightArrow: right
        case .keyboardUpArrow: up
        case .keyboardDownArrow: down
        default:
            (UIKeyboardHIDUsage.keyboardF1.rawValue...UIKeyboardHIDUsage.keyboardF12.rawValue).contains(code.rawValue)
                ? f1 + UInt32(code.rawValue - UIKeyboardHIDUsage.keyboardF1.rawValue)
                : nil
        }
    }
}

/// The Mac server reads the Alt keysym as Command and the Meta keysym as Option.
enum ModifierKey: CaseIterable, Identifiable {
    case command, option, control, shift

    var id: Self { self }

    var keysym: UInt32 {
        switch self {
        case .shift: 0xFFE1
        case .control: 0xFFE3
        case .option: 0xFFE7
        case .command: 0xFFE9
        }
    }

    var symbolName: String {
        switch self {
        case .command: "command"
        case .option: "option"
        case .control: "control"
        case .shift: "shift"
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .command: "Command"
        case .option: "Option"
        case .control: "Control"
        case .shift: "Shift"
        }
    }

    init?(_ code: UIKeyboardHIDUsage) {
        switch code {
        case .keyboardLeftGUI, .keyboardRightGUI: self = .command
        case .keyboardLeftAlt, .keyboardRightAlt: self = .option
        case .keyboardLeftControl, .keyboardRightControl: self = .control
        case .keyboardLeftShift, .keyboardRightShift: self = .shift
        default: return nil
        }
    }
}
