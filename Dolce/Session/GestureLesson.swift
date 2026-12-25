import SwiftUI

/// The first use of the trackpad gestures. Each step ends when the person does its gesture.
enum GestureLesson: Int, CaseIterable {
    case movePointer, scroll, click, rightClick, openKeyboard, type, slideOverKeys, finished

    static let stepCount = 6

    var next: GestureLesson? { GestureLesson(rawValue: rawValue + 1) }

    /// The step to open the keyboard shows only if the keyboard is closed. Thus, it has the number of the step after it.
    var step: Int? {
        switch self {
        case .movePointer: 1
        case .scroll: 2
        case .click: 3
        case .rightClick: 4
        case .openKeyboard, .type: 5
        case .slideOverKeys: 6
        case .finished: nil
        }
    }

    var needsKeyboard: Bool { self == .type || self == .slideOverKeys }

    /// A click in these steps must not press something on the Mac.
    var button: PointerButtons? {
        switch self {
        case .click: .left
        case .rightClick: .right
        default: nil
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .movePointer: "Slide one finger on the picture"
        case .scroll: "Slide two fingers"
        case .click: "Tap to click"
        case .rightClick: "Tap with two fingers to right-click"
        case .openKeyboard: "Open the keyboard"
        case .type: "Tap a key to type"
        case .slideOverKeys: "Slide over the keys"
        case .finished: "That is all"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .movePointer: "The pointer goes to your finger and follows it."
        case .scroll: "Up, down or sideways. This scrolls the window below your fingers."
        case .click: "To drag, hold one finger, then slide."
        case .rightClick: "You can also hold one finger, then lift it."
        case .openKeyboard: "Tap the keyboard button. The keyboard also opens when you tap a text field."
        case .type: "In this practice, the Mac does not get the key."
        case .slideOverKeys: "The keyboard is also a trackpad. Two fingers scroll. Click and Right are the mouse buttons."
        case .finished: "To see this again, open Shortcuts > Practice Gestures."
        }
    }
}
