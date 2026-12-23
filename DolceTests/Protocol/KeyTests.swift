import UIKit
import XCTest
@testable import Dolce

final class KeyTests: XCTestCase {
    func testCharacters() {
        XCTAssertEqual(Keysym.character("\n"), Keysym.returnKey)
        XCTAssertEqual(Keysym.character("\r"), Keysym.returnKey)
        XCTAssertEqual(Keysym.character("\t"), Keysym.tab)
        XCTAssertEqual(Keysym.character("a"), 0x61)
        XCTAssertEqual(Keysym.character("é"), 0xE9)
        XCTAssertEqual(Keysym.character("€"), 0x0100_20AC)
        XCTAssertNil(Keysym.character("\u{7F}"))
    }

    func testShift() {
        for scalar in "AZÉ~!@#$%^&*()_+{}|:\"<>?".unicodeScalars { XCTAssertTrue(Keysym.needsShift(scalar), "\(scalar)") }
        for scalar in "az1-=[];',./é ".unicodeScalars { XCTAssertFalse(Keysym.needsShift(scalar), "\(scalar)") }
    }

    func testSpecialKeys() {
        let expected: [(UIKeyboardHIDUsage, UInt32)] = [
            (.keyboardReturnOrEnter, 0xFF0D), (.keypadEnter, 0xFF8D), (.keyboardEscape, 0xFF1B),
            (.keyboardDeleteOrBackspace, 0xFF08), (.keyboardDeleteForward, 0xFFFF), (.keyboardTab, 0xFF09),
            (.keyboardSpacebar, 0x20), (.keyboardHome, 0xFF50), (.keyboardEnd, 0xFF57), (.keyboardPageUp, 0xFF55),
            (.keyboardPageDown, 0xFF56), (.keyboardLeftArrow, 0xFF51), (.keyboardRightArrow, 0xFF53),
            (.keyboardUpArrow, 0xFF52), (.keyboardDownArrow, 0xFF54), (.keyboardF1, 0xFFBE), (.keyboardF12, 0xFFC9),
        ]
        for (code, keysym) in expected { XCTAssertEqual(Keysym.special(code), keysym, "\(code.rawValue)") }
        XCTAssertNil(Keysym.special(.keyboardA))
    }

    func testModifiers() {
        let expected: [(ModifierKey, [UIKeyboardHIDUsage], UInt32, String, String)] = [
            (.command, [.keyboardLeftGUI, .keyboardRightGUI], 0xFFE9, "command", "Command"),
            (.option, [.keyboardLeftAlt, .keyboardRightAlt], 0xFFE7, "option", "Option"),
            (.control, [.keyboardLeftControl, .keyboardRightControl], 0xFFE3, "control", "Control"),
            (.shift, [.keyboardLeftShift, .keyboardRightShift], 0xFFE1, "shift", "Shift"),
        ]
        XCTAssertEqual(ModifierKey.allCases, expected.map(\.0))
        for (modifier, codes, keysym, symbol, title) in expected {
            for code in codes { XCTAssertEqual(ModifierKey(code), modifier) }
            XCTAssertEqual(modifier.id, modifier)
            XCTAssertEqual(modifier.keysym, keysym)
            XCTAssertEqual(modifier.symbolName, symbol)
            XCTAssertEqual(String(localized: modifier.title), title)
        }
        XCTAssertNil(ModifierKey(.keyboardA))
    }
}
