import UIKit
import XCTest
@testable import Dolce

private final class FakePan: UIPanGestureRecognizer {
    var (fakeState, delta, place, speed) = (State.began, CGPoint.zero, CGPoint.zero, CGPoint.zero)
    override var state: State { get { fakeState } set {} }
    override func translation(in view: UIView?) -> CGPoint { delta }
    override func setTranslation(_ translation: CGPoint, in view: UIView?) { delta = translation }
    override func velocity(in view: UIView?) -> CGPoint { speed }
    override func location(in view: UIView?) -> CGPoint { place }
}

private final class FakeHold: UILongPressGestureRecognizer {
    var (fakeState, place) = (State.began, CGPoint.zero)
    override var state: State { get { fakeState } set {} }
    override func location(in view: UIView?) -> CGPoint { place }
}

private final class FakeTap: UITapGestureRecognizer {
    var place = CGPoint.zero
    override func location(in view: UIView?) -> CGPoint { place }
}

private final class FakePinch: UIPinchGestureRecognizer {
    var (fakeState, factor, place) = (State.began, CGFloat(1), CGPoint.zero)
    override var state: State { get { fakeState } set {} }
    override var scale: CGFloat { get { factor } set { factor = newValue } }
    override func location(in view: UIView?) -> CGPoint { place }
}

private final class FakeHover: UIHoverGestureRecognizer {
    var (fakeState, place) = (State.began, CGPoint.zero)
    override var state: State { get { fakeState } set {} }
    override func location(in view: UIView?) -> CGPoint { place }
}

private final class FakeTouch: UITouch {
    var (kind, step, place) = (TouchType.indirectPointer, Phase.began, CGPoint.zero)
    override var type: TouchType { kind }
    override var phase: Phase { step }
    override func location(in view: UIView?) -> CGPoint { place }
}

private final class FakeEvent: UIEvent {
    var mask: UIEvent.ButtonMask = []
    override var buttonMask: UIEvent.ButtonMask { mask }
}

private final class FakeKey: UIKey {
    nonisolated(unsafe) static var values: [ObjectIdentifier: (code: UIKeyboardHIDUsage, text: String, plain: String, flags: UIKeyModifierFlags)] = [:]
    private var value: (code: UIKeyboardHIDUsage, text: String, plain: String, flags: UIKeyModifierFlags) {
        Self.values[ObjectIdentifier(self)]!
    }
    override var keyCode: UIKeyboardHIDUsage { value.code }
    override var characters: String { value.text }
    override var charactersIgnoringModifiers: String { value.plain }
    override var modifierFlags: UIKeyModifierFlags { value.flags }
}

private final class FakePress: UIPress {
    nonisolated(unsafe) static var keys: [ObjectIdentifier: UIKey] = [:]
    override var key: UIKey? { Self.keys[ObjectIdentifier(self)] }

    /// UIKit gives no initializer for keys. The process keeps these objects until it stops.
    static func make(
        _ code: UIKeyboardHIDUsage, _ text: String = "", plain: String? = nil, flags: UIKeyModifierFlags = []
    ) -> FakePress {
        let key = Unmanaged.passRetained(class_createInstance(FakeKey.self, 0) as! FakeKey).takeUnretainedValue()
        FakeKey.values[ObjectIdentifier(key)] = (code, text, plain ?? text, flags)
        let press = withoutKey()
        keys[ObjectIdentifier(press)] = key
        return press
    }

    static func withoutKey() -> FakePress {
        Unmanaged.passRetained(class_createInstance(FakePress.self, 0) as! FakePress).takeUnretainedValue()
    }
}

/// The view is 400 x 800 points and the desktop is 200 x 100 pixels. Thus, the picture is at the top, and black is below it.
@MainActor
final class RemoteDisplayViewTests: XCTestCase {
    private var fixture: SessionFixture!
    private var screen: Screen!
    private var view: RemoteDisplayView!
    private var session: RemoteSession { fixture.session }
    private let black = CGPoint(x: 200, y: 600)

    /// An async `setUp` would block the tasks of the main actor that this setup waits for.
    override nonisolated func setUpWithError() throws {
        nonisolated(unsafe) let test = self
        try MainActor.assumeIsolated { try test.prepare() }
    }

    private func prepare() throws {
        fixture = SessionFixture()
        screen = Screen(size: CGSize(width: 400, height: 800))
        view = RemoteDisplayView(session: fixture.session)
        view.frame = screen.window.bounds
        screen.window.addSubview(view)
        screen.window.makeKeyAndVisible()
        waitUntil { fixture.allClients.count == 1 }
        try fixture.connect(width: 200, height: 100)
        view.layoutIfNeeded()
    }

    override func tearDown() async throws {
        view.removeFromSuperview()
        screen.close()
        fixture.close()
        (view, screen, fixture) = (nil, nil, nil)
    }

    private func call(_ action: String, _ recognizer: UIGestureRecognizer) {
        view.perform(NSSelectorFromString(action + ":"), with: recognizer)
    }

    private func render(_ count: Int = 1) {
        for _ in 0..<count { view.perform(NSSelectorFromString("renderIfNeeded")) }
    }

    /// The point of the view that shows this desktop pixel. The top of the picture is below the safe area.
    private func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x * 2, y: view.convert(screen.window.safeAreaLayoutGuide.layoutFrame, from: screen.window).minY + y * 2)
    }

    private func buttons() -> [UInt8] { fixture.client.take().filter { $0[0] == 5 }.map { $0[1] } }
    private func key(_ keysym: UInt32, _ isDown: Bool) -> Data { ClientMessage.key(keysym, isDown: isDown) }

    private func assertPointer(_ x: CGFloat, _ y: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(session.pointer.x, x, accuracy: 0.6, file: file, line: line)
        XCTAssertEqual(session.pointer.y, y, accuracy: 0.6, file: file, line: line)
    }

    // MARK: Rendering

    func testRenderingPausesWithoutChanges() {
        let shape = CursorShape(width: 1, height: 1, hotspotX: 0, hotspotY: 0, premultipliedBGRA: [1])
        fixture.post(.cursorShape(shape), .framePresented)
        render(40)
        XCTAssertNotNil(session.trackpadHintArea)
        view.setNeedsRender()
        view.traitOverrides.displayScale = 2
        view.updateTraitsIfNeeded()
        view.layoutIfNeeded()
        XCTAssertEqual((view.layer as? CAMetalLayer)?.drawableSize, CGSize(width: 800, height: 1600))
        view.safeAreaInsetsDidChange()
    }

    func testAnExistingCursorAndNoSize() {
        let shape = CursorShape(width: 1, height: 1, hotspotX: 0, hotspotY: 0, premultipliedBGRA: [1])
        fixture.post(.cursorShape(shape))
        let second = RemoteDisplayView(session: session)
        second.layoutIfNeeded()
        XCTAssertTrue(session.display === second)
        second.frame.size = CGSize(width: 100, height: 100)
        second.layoutSubviews()
        XCTAssertEqual((second.layer as? CAMetalLayer)?.drawableSize.width, 100 * second.contentScaleFactor)
        session.display = view
    }

    func testTheControlBarGetsNoTouches() {
        XCTAssertTrue(view.point(inside: black, with: nil))
        XCTAssertFalse(view.point(inside: CGPoint(x: 200, y: 790), with: nil))
        XCTAssertFalse(view.point(inside: CGPoint(x: -1, y: 0), with: nil))
    }

    // MARK: Touch

    func testDragOnThePicture() {
        let pan = FakePan()
        (pan.place, pan.delta) = (place(60, 50), CGPoint(x: 20, y: 0))
        call("handleDrag", pan)
        assertPointer(60, 50)
        (pan.fakeState, pan.place) = (.changed, place(70, 20))
        call("handleDrag", pan)
        assertPointer(70, 20)
        pan.fakeState = .ended
        call("handleDrag", pan)
        pan.fakeState = .possible
        call("handleDrag", pan)
        XCTAssertEqual(buttons(), [0, 1, 1, 1, 0])
    }

    func testDragOnTheBlackArea() {
        let pan = FakePan()
        (pan.place, pan.delta) = (black, CGPoint(x: 20, y: 10))
        call("handleDrag", pan)
        assertPointer(110, 55)
        (pan.fakeState, pan.delta, pan.speed) = (.changed, CGPoint(x: -20, y: 0), CGPoint(x: 900, y: 0))
        call("handleDrag", pan)
        assertPointer(90, 55)
        XCTAssertEqual(buttons(), [0, 0])
        XCTAssertTrue(fixture.storage.defaults.bool(forKey: "knowsTrackpad"))
    }

    func testHold() {
        let hold = FakeHold()
        hold.place = place(20, 30)
        call("handleHold", hold)
        assertPointer(20, 30)
        XCTAssertEqual(buttons(), [0, 4, 0])
        hold.place = black
        call("handleHold", hold)
        (hold.fakeState, hold.place) = (.changed, CGPoint(x: black.x + 20, y: black.y))
        call("handleHold", hold)
        assertPointer(30, 30)
        hold.fakeState = .cancelled
        call("handleHold", hold)
        hold.fakeState = .possible
        call("handleHold", hold)
        XCTAssertEqual(buttons(), [1, 1, 0])
    }

    func testTaps() {
        let tap = FakeTap()
        tap.place = place(10, 10)
        call("handleTap", tap)
        assertPointer(10, 10)
        tap.place = black
        call("handleSecondaryTap", tap)
        assertPointer(10, 10)
        XCTAssertEqual(buttons(), [0, 1, 0, 4, 0])
    }

    func testFullTrackpad() {
        screen.window.frame.size = CGSize(width: 800, height: 400)
        view.frame = screen.window.bounds
        view.layoutIfNeeded()
        session.usesFullTrackpad = true
        let tap = FakeTap()
        tap.place = CGPoint(x: 300, y: 200)
        call("handleTap", tap)
        assertPointer(100, 50)
    }

    func testScroll() {
        let pan = FakePan()
        (pan.place, pan.delta) = (place(10, 10), CGPoint(x: 0, y: 5))
        call("handleTwoFingerPan", pan)
        (pan.fakeState, pan.delta) = (.changed, CGPoint(x: 0, y: 6))
        call("handleTwoFingerPan", pan)
        (pan.fakeState, pan.delta) = (.ended, CGPoint(x: 0, y: 7))
        call("handleWheel", pan)
        assertPointer(10, 10)
        let point = (Int(session.pointer.x), Int(session.pointer.y))
        XCTAssertEqual(fixture.client.take().dropFirst(), [
            AppleMessage.scroll(x: 0, y: 5, at: point, phase: .began),
            AppleMessage.scroll(x: 0, y: 6, at: point, phase: .changed),
            AppleMessage.scroll(x: 0, y: 7, at: point, phase: .ended),
        ])
    }

    func testPinchAndPan() {
        let (pinch, pan, tap) = (FakePinch(), FakePan(), FakeTap())
        pinch.place = place(100, 50)
        pinch.factor = 1.05
        call("handlePinch", pinch)
        pinch.factor = 1.2
        call("handlePinch", pinch)
        pinch.fakeState = .changed
        pinch.factor = 2
        call("handlePinch", pinch)
        XCTAssertEqual(pinch.factor, 1)
        pan.delta = CGPoint(x: 40, y: 0)
        call("handleTwoFingerPan", pan)
        pinch.fakeState = .ended
        call("handlePinch", pinch)
        pan.delta = CGPoint(x: 40, y: 0)
        call("handleThreeFingerPan", pan)
        tap.place = place(100, 50)
        call("handleTap", tap)
        assertPointer(80, 25)
    }

    func testHover() {
        let hover = FakeHover()
        hover.place = place(33, 44)
        call("handleHover", hover)
        assertPointer(33, 44)
        (hover.fakeState, hover.place) = (.ended, place(1, 1))
        call("handleHover", hover)
        assertPointer(33, 44)
    }

    func testThePointerComesIntoViewAfterATrackpadMove() {
        let (pinch, pan) = (FakePinch(), FakePan())
        pinch.factor = 1.2
        pinch.place = place(0, 0)
        call("handlePinch", pinch)
        pinch.factor = 6
        call("handlePinch", pinch)
        pinch.fakeState = .ended
        call("handlePinch", pinch)
        render(60)
        (pan.place, pan.delta) = (black, CGPoint(x: 1000, y: 0))
        call("handleDrag", pan)
        XCTAssertEqual(session.pointer.x, 199)
        let hover = FakeHover()
        hover.place = place(0, 4)
        call("handleHover", hover)
        assertPointer(150, 1)
    }

    func testSimultaneousGestures() {
        let twoFingers = UIPanGestureRecognizer()
        twoFingers.minimumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer()
        XCTAssertTrue(view.gestureRecognizer(pinch, shouldRecognizeSimultaneouslyWith: twoFingers))
        XCTAssertTrue(view.gestureRecognizer(twoFingers, shouldRecognizeSimultaneouslyWith: pinch))
        XCTAssertFalse(view.gestureRecognizer(pinch, shouldRecognizeSimultaneouslyWith: UITapGestureRecognizer()))
        XCTAssertFalse(view.gestureRecognizer(twoFingers, shouldRecognizeSimultaneouslyWith: UIPanGestureRecognizer()))
    }

    // MARK: Mouse

    func testMouse() {
        let (touch, event) = (FakeTouch(), FakeEvent())
        session.showsControls = true
        _ = view.resignFirstResponder()
        touch.place = place(5, 5)
        event.mask = [.primary, .secondary, .button(3)]
        view.touchesBegan([touch], with: event)
        XCTAssertFalse(session.showsControls)
        XCTAssertTrue(view.isFirstResponder)
        assertPointer(5, 5)
        touch.step = .moved
        view.touchesMoved([touch], with: nil)
        touch.step = .ended
        view.touchesEnded([touch], with: event)
        touch.step = .cancelled
        view.touchesCancelled([touch], with: event)
        XCTAssertEqual(buttons(), [0, 7, 1, 0])
        touch.kind = .direct
        touch.place = place(50, 50)
        view.touchesMoved([touch], with: event)
        assertPointer(5, 5)
    }

    func testTheRemotePointerStyle() {
        let interaction = UIPointerInteraction()
        let region = UIPointerRegion(rect: .zero)
        XCTAssertNotNil(view.pointerInteraction(interaction, styleFor: region))
    }

    // MARK: Hardware keyboard

    func testHardwareKeys() {
        let shift = FakePress.make(.keyboardLeftShift)
        let letter = FakePress.make(.keyboardA, "A", plain: "a", flags: .shift)
        view.pressesBegan([shift], with: nil)
        view.pressesBegan([letter], with: nil)
        view.pressesEnded([letter], with: nil)
        view.pressesCancelled([shift], with: nil)
        XCTAssertEqual(fixture.client.take(), [key(0xFFE1, true), key(0x41, true), key(0x41, false), key(0xFFE1, false)])

        let copy = FakePress.make(.keyboardC, "\u{3}", plain: "c", flags: .command)
        view.pressesBegan([copy], with: nil)
        view.releaseHardwareKeys()
        XCTAssertEqual(fixture.client.take(), [key(0x63, true), key(0x63, false)])

        let arrow = FakePress.make(.keyboardLeftArrow)
        view.pressesBegan([arrow], with: nil)
        view.pressesEnded([arrow], with: nil)
        XCTAssertEqual(fixture.client.take(), [key(Keysym.left, true), key(Keysym.left, false)])
    }

    func testUnknownKeysGoToUIKit() {
        let unknown: Set<UIPress> = [FakePress.withoutKey(), FakePress.make(.keyboardF13)]
        view.pressesBegan(unknown, with: nil)
        view.pressesEnded(unknown, with: nil)
        view.pressesCancelled(unknown, with: nil)
        XCTAssertEqual(fixture.client.take(), [])
    }

    func testKeyRepeat() {
        let letter = FakePress.make(.keyboardA, "a")
        view.pressesBegan([letter], with: nil)
        for count in 1...3 {
            waitUntil { fixture.timing.sleeps.count == count && fixture.timing.sleeperCount == 1 }
            fixture.timing.wake()
        }
        waitUntil { fixture.timing.sleeps.count == 4 }
        XCTAssertEqual(fixture.timing.sleeps, [.milliseconds(400)] + Array(repeating: .milliseconds(35), count: 3))
        view.pressesEnded([letter], with: nil)
        XCTAssertEqual(fixture.client.take(), Array(repeating: key(0x61, true), count: 4) + [key(0x61, false)])
        waitUntil { fixture.timing.sleeperCount == 0 }
        screen.layOut()
        XCTAssertEqual(fixture.client.take(), [])
    }

    // MARK: Software keyboard

    func testSoftwareKeyboard() {
        XCTAssertTrue(view.hasText)
        view.insertText("a")
        view.deleteBackward()
        XCTAssertEqual(fixture.client.take(), [
            key(0x61, true), key(0x61, false), key(Keysym.backspace, true), key(Keysym.backspace, false),
        ])
        XCTAssertNotNil(view.inputView)
        _ = view.resignFirstResponder()
        session.isKeyboardVisible = true
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertNil(view.inputView)
        view.layoutIfNeeded()
        XCTAssertTrue(view.resignFirstResponder())
        waitUntil { !session.isKeyboardVisible }
    }

    func testTextTraitsDoNotChange() {
        view.autocorrectionType = .yes
        view.autocapitalizationType = .words
        view.spellCheckingType = .yes
        view.smartQuotesType = .yes
        view.smartDashesType = .yes
        view.smartInsertDeleteType = .yes
        XCTAssertEqual(view.autocorrectionType, .no)
        XCTAssertEqual(view.autocapitalizationType, .none)
        XCTAssertEqual(view.spellCheckingType, .no)
        XCTAssertEqual(view.smartQuotesType, .no)
        XCTAssertEqual(view.smartDashesType, .no)
        XCTAssertEqual(view.smartInsertDeleteType, .no)
    }
}
