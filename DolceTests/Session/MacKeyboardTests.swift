import UIKit
import XCTest
@testable import Dolce

private final class Finger: UITouch {
    var place = CGPoint.zero
    var time: TimeInterval = 0
    override func location(in view: UIView?) -> CGPoint { place }
    override var timestamp: TimeInterval { time }
}

private final class FakeScroll: UIPanGestureRecognizer {
    var (fakeState, delta) = (State.began, CGPoint.zero)
    override var state: State { get { fakeState } set {} }
    override func translation(in view: UIView?) -> CGPoint { delta }
    override func setTranslation(_ translation: CGPoint, in view: UIView?) { delta = translation }
    override func velocity(in view: UIView?) -> CGPoint { .zero }
}

@MainActor
final class MacKeyboardTests: XCTestCase {
    private static let size = CGSize(width: 400, height: 256)
    private var fixture: SessionFixture!
    private var screen: Screen!
    private var display: RemoteDisplayView!
    private var keyboard: MacKeyboardView!
    private var session: RemoteSession { fixture.session }

    override nonisolated func setUpWithError() throws {
        nonisolated(unsafe) let test = self
        try MainActor.assumeIsolated { try test.prepare() }
    }

    private func prepare() throws {
        fixture = SessionFixture()
        screen = Screen(size: CGSize(width: 400, height: 800))
        display = RemoteDisplayView(session: session)
        display.frame = screen.window.bounds
        screen.window.addSubview(display)
        waitUntil { fixture.allClients.count == 1 }
        try fixture.connect(width: 200, height: 100)
        keyboard = MacKeyboardView(session: session)
        keyboard.frame = CGRect(origin: CGPoint(x: 0, y: 544), size: Self.size)
        screen.window.addSubview(keyboard)
        keyboard.layoutIfNeeded()
    }

    override func tearDown() async throws {
        keyboard.removeFromSuperview()
        display.removeFromSuperview()
        screen.close()
        fixture.close()
        (keyboard, display, screen, fixture) = (nil, nil, nil, nil)
    }

    private func center(_ key: MacKey, showsSymbols: Bool = false) -> CGPoint {
        let layout = MacKeyboardLayout(size: Self.size, showsSymbols: showsSymbols, isShifted: false)
        let frame = layout.places.first { $0.key == key }!.frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func special(_ keysym: UInt32) -> MacKey {
        MacKeyboardLayout(size: Self.size, showsSymbols: false, isShifted: false).places.map(\.key).first {
            if case .special(keysym, _) = $0 { true } else { false }
        }!
    }

    private func press(_ place: CGPoint) -> Finger {
        let finger = Finger()
        finger.place = place
        keyboard.touchesBegan([finger], with: nil)
        return finger
    }

    private func slide(_ fingers: Finger..., by step: CGPoint, count: Int = 5) {
        for _ in 0..<count {
            for finger in fingers {
                finger.place = CGPoint(x: finger.place.x + step.x, y: finger.place.y + step.y)
                finger.time += 0.01
                keyboard.touchesMoved([finger], with: nil)
            }
        }
    }

    private func lift(_ fingers: Finger...) { keyboard.touchesEnded(Set(fingers), with: nil) }

    private func tap(_ place: CGPoint) { lift(press(place)) }

    private func keys() -> [Data] { fixture.client.take().filter { $0[0] == 4 } }
    private func stroke(_ keysym: UInt32) -> [Data] {
        [ClientMessage.key(keysym, isDown: true), ClientMessage.key(keysym, isDown: false)]
    }

    private func scrolled() -> CGPoint {
        fixture.client.take().filter { $0[0] == 0x17 }.map(\.bytes).reduce(into: CGPoint.zero) { sum, message in
            sum.x += CGFloat(message.bigEndian(at: 26, as: Int32.self))
            sum.y += CGFloat(message.bigEndian(at: 30, as: Int32.self))
        }
    }

    // MARK: Keys

    func testTyping() {
        tap(center(.character("a")))
        XCTAssertEqual(keys(), stroke(0x61))
        tap(center(.shift))
        tap(center(.character("a")))
        tap(center(.character("a")))
        XCTAssertEqual(keys().filter { $0[7] == 0x41 || $0[7] == 0x61 }, stroke(0x41) + stroke(0x61))
        tap(center(.space))
        tap(center(special(Keysym.returnKey)))
        XCTAssertEqual(keys(), stroke(Keysym.space) + stroke(Keysym.returnKey))
        tap(center(.symbols))
        tap(center(.character("1"), showsSymbols: true))
        XCTAssertEqual(keys(), stroke(0x31))
    }

    func testFastTypingKeepsTheOrder() {
        let (first, second) = (press(center(.character("t"))), press(center(.character("h"))))
        lift(second)
        lift(first)
        XCTAssertEqual(keys(), stroke(0x74) + stroke(0x68))
    }

    func testHoldingShiftTypesACapital() {
        let shift = press(center(.shift))
        tap(center(.character("a")))
        lift(shift)
        tap(center(.character("a")))
        XCTAssertEqual(keys().filter { $0[7] == 0x41 || $0[7] == 0x61 }, stroke(0x41) + stroke(0x61))
    }

    func testFastTypingAfterShiftTypesOneCapital() {
        tap(center(.shift))
        let (first, second) = (press(center(.character("h"))), press(center(.character("i"))))
        lift(first)
        lift(second)
        XCTAssertEqual(keys().filter { $0[7] != 0xE1 }, stroke(0x48) + stroke(0x69))
    }

    func testAKeyDoesNotStopADragOnThePicture() {
        session.setButtons(.left)
        let command = press(center(.modifier(.command)))
        XCTAssertEqual(session.buttons, .left)
        lift(command)
        XCTAssertEqual(session.buttons, .left)
        session.setButtons([])
    }

    func testATurnEndsTheScroll() {
        let fingers = [press(center(.character("d"))), press(center(.character("g")))]
        slide(fingers[0], fingers[1], by: CGPoint(x: 0, y: 12))
        _ = fixture.client.take()
        keyboard.halves = SessionLayout.keyboardHalves(in: CGSize(width: 874, height: 402), insets: .zero)
        XCTAssertEqual(
            fixture.client.take().filter { $0[0] == 0x17 }.map { $0.bytes.bigEndian(at: 38, as: UInt32.self) },
            [ScrollPhase.ended.rawValue]
        )
    }

    func testModifiersAndKeyboardKeys() {
        tap(center(.modifier(.command)))
        XCTAssertEqual(session.stickyModifiers, [.command])
        session.isKeyboardVisible = true
        tap(center(.hide))
        XCTAssertFalse(session.isKeyboardVisible)
    }

    func testACancelledTapTypesNothing() {
        keyboard.touchesCancelled([press(center(.character("a")))], with: nil)
        XCTAssertEqual(keys(), [])
    }

    func testAHeldLetterOffersAccents() {
        let finger = press(center(.character("e")))
        RunLoop.main.run(until: .now + 0.5)
        XCTAssertEqual(keys(), [])
        slide(finger, by: CGPoint(x: 8, y: 0))
        lift(finger)
        XCTAssertEqual(keys(), stroke(0xE9), "One option to the right is é")
        XCTAssertEqual(session.pointer, CGPoint(x: 100, y: 50))
        let still = press(center(.character("e")))
        RunLoop.main.run(until: .now + 0.5)
        lift(still)
        XCTAssertEqual(keys(), stroke(0x65))
    }

    func testAccentsFitInTheKeyboard() {
        XCTAssertEqual(KeyAccents.variants(of: "S"), ["Ś", "Š"], "ß has no capital with one character")
        let size = CGSize(width: 874, height: 402)
        let halves = SessionLayout.keyboardHalves(in: size, insets: .zero)
        for letters in LetterLayout.allCases {
            for split in [nil, halves] {
                let layout = MacKeyboardLayout(size: size, halves: split, letters: letters, showsSymbols: false, isShifted: false)
                XCTAssertEqual(Set(layout.places.map(\.key)).count, layout.places.count - (split == nil ? 0 : 1), "Each letter has one key")
                for place in layout.places {
                    guard case .character(let character) = place.key else { continue }
                    let area = split.map { $0.left.contains(place.frame) ? $0.left : $0.right } ?? CGRect(origin: .zero, size: size)
                    guard let accents = KeyAccents(of: character, at: place.frame, in: area) else { continue }
                    XCTAssertTrue(area.contains(accents.frame), "\(letters) \(character)")
                    XCTAssertEqual(accents.index(at: place.frame.midX), 0)
                }
            }
        }
    }

    func testLocalLayouts() {
        func layout(_ language: String) -> LetterLayout { .usual(for: Locale.Language(identifier: language)) }
        XCTAssertEqual(["en-US", "fr-FR", "fr-CA", "de-AT", "es-MX", "ja"].map(layout), [.qwerty, .azerty, .qwerty, .qwertz, .spanish, .qwerty])
        session.letterLayout = .azerty
        tap(center(.character("q")))
        XCTAssertEqual(keys(), stroke(0x61), "A is in the place of Q")
        XCTAssertEqual(LetterLayout.saved(in: fixture.storage.defaults), .azerty)
    }

    func testKeyRepeat() {
        let finger = press(center(special(Keysym.backspace)))
        waitUntil { fixture.client.messages.count >= 6 }
        lift(finger)
        let sent = keys()
        XCTAssertEqual(Array(sent.prefix(2)), stroke(Keysym.backspace))
        RunLoop.main.run(until: .now + 0.15)
        XCTAssertEqual(keys(), [], "The release stops the repeat and types nothing")
    }

    // MARK: Trackpad

    func testASlideMovesThePointerAndTypesNothing() {
        let before = session.pointer
        let finger = press(center(.character("f")))
        slide(finger, by: CGPoint(x: 12, y: 0))
        lift(finger)
        XCTAssertGreaterThan(session.pointer.x, before.x)
        XCTAssertEqual(session.pointer.y, before.y)
        XCTAssertEqual(keys(), [])
    }

    func testEachKeyMovesThePointer() {
        for key in [MacKey.character("p"), .space, special(Keysym.returnKey), .hide] {
            let finger = press(center(key))
            slide(finger, by: CGPoint(x: -3, y: 12))
            let sent = fixture.client.take()
            XCTAssertTrue(sent.contains { $0[0] == 5 }, "\(key)")
            XCTAssertFalse(sent.contains { $0[0] == 0x17 || $0[0] == 4 }, "\(key) must not scroll or type")
            slide(finger, by: CGPoint(x: 3, y: -12))
            lift(finger)
            _ = fixture.client.take()
        }
    }

    func testTwoFingersScroll() {
        let fingers = [press(center(.character("d"))), press(center(.character("g")))]
        slide(fingers[0], fingers[1], by: CGPoint(x: 2, y: 12))
        let vertical = scrolled()
        XCTAssertEqual(vertical.y, 144, accuracy: 20)
        XCTAssertEqual(vertical.x, 0, "The scroll keeps its axis")
        lift(fingers[0], fingers[1])
        _ = fixture.client.take()
        let others = [press(center(.character("d"))), press(center(.character("g")))]
        slide(others[0], others[1], by: CGPoint(x: -12, y: 2))
        let horizontal = scrolled()
        XCTAssertEqual(horizontal.x, -144, accuracy: 20)
        XCTAssertEqual(horizontal.y, 0)
        lift(others[0], others[1])
        XCTAssertEqual(keys(), [])
    }

    func testHardwareTrackpadScroll() {
        let scroll = FakeScroll()
        scroll.delta = CGPoint(x: 2, y: 5)
        for state in [UIGestureRecognizer.State.began, .changed, .ended] {
            scroll.fakeState = state
            keyboard.perform(NSSelectorFromString("handleHardwareScroll:"), with: scroll)
        }
        XCTAssertEqual(scrolled(), CGPoint(x: 2, y: 5))
    }

    func testDragWithTheClickKey() {
        let click = press(center(.leftButton))
        XCTAssertEqual(session.buttons, .left)
        let finger = press(center(.character("f")))
        slide(finger, by: CGPoint(x: 12, y: 0))
        let moves = fixture.client.take().filter { $0[0] == 5 }.map { $0[1] }
        XCTAssertGreaterThan(moves.count, 1, "The press and one or more moves")
        XCTAssertTrue(moves.allSatisfy { $0 == 1 })
        lift(finger, click)
        XCTAssertEqual(session.buttons, [])
        let right = press(center(.rightButton))
        let second = press(center(.character("f")))
        XCTAssertEqual(session.buttons, .right)
        lift(second, right)
        XCTAssertEqual(session.buttons, [])
        _ = fixture.client.take()
        tap(center(.leftButton))
        XCTAssertEqual(fixture.client.take().filter { $0[0] == 5 }.map { $0[1] }, [1, 0])
    }

    // MARK: Lessons

    func testThePractice() {
        session.isKeyboardVisible = true
        session.startGestureLessons()
        for lesson in [GestureLesson.movePointer, .scroll] { session.practiced(lesson) }
        _ = fixture.client.take()
        tap(center(.leftButton))
        XCTAssertEqual(session.gestureLesson, .rightClick)
        tap(center(.rightButton))
        XCTAssertEqual(session.gestureLesson, .type, "The keyboard is already open")
        XCTAssertEqual(fixture.client.take().filter { $0[0] == 5 }.count, 4, "The practice clicks work")
        tap(center(.hide))
        XCTAssertEqual(session.gestureLesson, .openKeyboard)
        session.isKeyboardVisible = true
        XCTAssertEqual(session.gestureLesson, .type)
        tap(center(.character("a")))
        XCTAssertEqual(session.gestureLesson, .slideOverKeys)
        XCTAssertEqual(keys(), stroke(0x61), "The practice key works")
        let finger = press(center(.character("f")))
        slide(finger, by: CGPoint(x: 12, y: 0))
        lift(finger)
        XCTAssertEqual(session.gestureLesson, .finished)
        session.endGestureLessons()
    }

    func testTheKeysAreInTheKeyboard() {
        let layout = MacKeyboardLayout(size: Self.size, showsSymbols: false, isShifted: false)
        let bounds = CGRect(origin: .zero, size: Self.size)
        XCTAssertTrue(layout.places.allSatisfy { bounds.contains($0.frame) })
    }

    // MARK: Halves

    func testHalves() throws {
        let size = CGSize(width: 874, height: 402)
        let halves = try XCTUnwrap(SessionLayout.keyboardHalves(in: size, insets: .zero))
        for showsSymbols in [false, true] {
            let layout = MacKeyboardLayout(size: size, halves: halves, showsSymbols: showsSymbols, isShifted: false)
            XCTAssertTrue(layout.places.allSatisfy { halves.left.contains($0.frame) || halves.right.contains($0.frame) })
            let full = MacKeyboardLayout(size: size, showsSymbols: showsSymbols, isShifted: false)
            let missing = Set(full.places.map(\.key)).subtracting(layout.places.map(\.key))
            XCTAssertEqual(missing, showsSymbols ? [.character("&")] : [], "The symbols of Shift include the missing key")
        }
        keyboard.halves = halves
        keyboard.frame = CGRect(origin: .zero, size: size)
        keyboard.layoutIfNeeded()
        XCTAssertTrue(keyboard.point(inside: CGPoint(x: halves.left.midX, y: 100), with: nil))
        XCTAssertFalse(keyboard.point(inside: CGPoint(x: size.width / 2, y: 100), with: nil), "The picture gets this touch")
        let layout = MacKeyboardLayout(size: size, halves: halves, showsSymbols: false, isShifted: false)
        func place(_ key: MacKey) -> CGPoint {
            let frame = layout.places.first { $0.key == key }!.frame
            return CGPoint(x: frame.midX, y: frame.midY)
        }
        tap(place(.character("q")))
        tap(place(.character("m")))
        XCTAssertEqual(keys(), stroke(0x71) + stroke(0x6D))
    }

    // MARK: VoiceOver

    func testVoiceOver() {
        func element(_ name: String) -> UIAccessibilityElement? {
            keyboard.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }.first { $0.accessibilityLabel == name }
        }
        for name in ["a", "Escape", "Tab", "Left", "Down", "Up", "Right", "Delete", "Return", "Command", "Space", "Hide Keyboard"] {
            XCTAssertNotNil(element(name), name)
        }
        XCTAssertEqual(element("a")?.accessibilityActivate(), true)
        XCTAssertEqual(keys(), stroke(0x61))
        _ = element("Shift")?.accessibilityActivate()
        XCTAssertEqual(element("Shift")?.accessibilityTraits.contains(.selected), true)
        XCTAssertNotNil(element("A"))
        _ = element("Numbers and Symbols")?.accessibilityActivate()
        XCTAssertNotNil(element("Letters"))
        _ = fixture.client.take()
        _ = element("Click")?.accessibilityActivate()
        _ = element("Right-Click")?.accessibilityActivate()
        XCTAssertEqual(fixture.client.take().filter { $0[0] == 5 }.map { $0[1] }, [1, 0, 4, 0])
    }
}
