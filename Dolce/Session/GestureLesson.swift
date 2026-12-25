import SwiftUI

/// The first use of the controls, on the demo Mac. Each step ends when the demo Mac reacts to its gesture.
enum GestureLesson: Int, CaseIterable {
    case welcome, movePointer, scroll, click, rightClick, openKeyboard, type, slideOverKeys, finished

    var next: GestureLesson? { GestureLesson(rawValue: rawValue + 1) }

    /// The step to open the keyboard has the number of the step after it, because it shows only if the keyboard is closed.
    var step: Int? {
        switch self {
        case .movePointer: 1
        case .scroll: 2
        case .click: 3
        case .rightClick: 4
        case .openKeyboard, .type: 5
        case .slideOverKeys: 6
        case .welcome, .finished: nil
        }
    }

    var comesBeforeKeyboard: Bool { rawValue < Self.openKeyboard.rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .welcome: "Welcome to Dolce"
        case .movePointer: "Slide one finger on the picture"
        case .scroll: "Slide two fingers on the list"
        case .click: "Tap a line in the list"
        case .rightClick: "Tap with two fingers"
        case .openKeyboard: "Tap the note"
        case .type: "Type some text"
        case .slideOverKeys: "Slide over the keys"
        case .finished: "You are ready"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .welcome: "Control your Mac from this screen. Try the gestures on a demo Mac first."
        case .movePointer: "The pointer goes to your finger and follows it."
        case .scroll: "Move them up or down to scroll."
        case .click: "A tap is a click. To drag, hold one finger, then slide."
        case .rightClick: "This is a right-click. It opens a menu."
        case .openKeyboard: "The keyboard opens when you tap a text field. You can also tap the keyboard button."
        case .type: "What you type appears in the note."
        case .slideOverKeys: "The keyboard is also a trackpad. Two fingers scroll. Click and Right are the mouse buttons."
        case .finished: "On the Mac, open System Settings > General > Sharing. Then turn on Screen Sharing."
        }
    }
}
