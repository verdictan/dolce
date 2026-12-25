import UIKit

/// The Mac server reads the Alt keysym as Command and the Meta keysym as Option.
enum ModifierKey: String, Codable, CaseIterable, Identifiable {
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

    static func held(in flags: UIKeyModifierFlags) -> [ModifierKey] {
        let all: [(UIKeyModifierFlags, ModifierKey)] = [
            (.command, .command), (.alternate, .option), (.control, .control), (.shift, .shift),
        ]
        return all.filter { flags.contains($0.0) }.map(\.1)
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
