import SwiftUI
import XCTest
@testable import Dolce

@MainActor
final class SessionViewTests: XCTestCase {
    private var fixture: SessionFixture!
    private var screen: Screen!
    private var calls: [String] = []
    private var session: RemoteSession { fixture.session }

    override func tearDown() async throws {
        screen?.close()
        fixture?.close()
        (screen, fixture) = (nil, nil)
    }

    private func key(_ keysym: UInt32, _ isDown: Bool) -> Data { ClientMessage.key(keysym, isDown: isDown) }

    // MARK: Session

    private func sessionView(_ phase: ScenePhase = .active) -> some View {
        SessionView(session: session) { self.calls.append("edit") }.environment(\.scenePhase, phase)
    }

    private func open(usesHighPerformance: Bool = false, size: CGSize = Screen.portrait) {
        fixture = SessionFixture(usesHighPerformance: usesHighPerformance)
        screen = Screen(sessionView(), size: size)
        waitUntil { fixture.allClients.count == 1 }
    }

    func testConnecting() {
        open(usesHighPerformance: true)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        screen.waitFor("Connecting to Studio")
        screen.waitFor("The Mac screen goes blank")
        screen.press("Cancel")
        XCTAssertEqual(fixture.client.stops, 1)
        screen.close()
        waitUntil { !UIApplication.shared.isIdleTimerDisabled }
    }

    func testFailure() {
        open()
        fixture.client.request.onEvent(.ended(RFBError.timedOut))
        screen.waitFor("The Mac did not answer.")
        screen.press("Connect Again")
        waitUntil { fixture.allClients.count == 2 }
        fixture.client.request.onEvent(.ended(RFBError.timedOut))
        screen.press("Edit Mac")
        XCTAssertEqual(calls, ["edit"])
        screen.press("Close")
    }

    func testConnectedInStandardMode() throws {
        open(usesHighPerformance: true)
        fixture.client.request.onEvent(.ended(RFBError.highPerformanceUnsupported))
        waitUntil { fixture.allClients.count == 2 }
        try fixture.connect(width: 200, height: 100)
        screen.waitFor("High Performance is not available.")
        waitUntil { fixture.timing.sleeps.contains(.seconds(8)) }
        fixture.timing.wake()
        waitUntil { !screen.shows("High Performance is not available.") }
    }

    func testScenePhases() throws {
        open()
        try fixture.connect()
        let phase = PhaseModel()
        screen.close()
        fixture.session.disconnect()
        screen = Screen(PhaseHost(phase: phase, session: session))
        waitUntil { session.display?.window === screen.window }
        session.connect()
        try fixture.connect()
        session.setKey(0x61, isDown: true)
        phase.value = .inactive
        waitUntil { fixture.storage.pictures[session.mac.id] != nil }
        XCTAssertEqual(fixture.client.take(), [key(0x61, true), key(0x61, false)])
        let count = fixture.allClients.count
        phase.value = .background
        screen.layOut()
        XCTAssertEqual(fixture.client.stops, 0)
        phase.value = .active
        waitUntil { fixture.client.messages.count == 2 }
        XCTAssertEqual(fixture.allClients.count, count)
    }

    // MARK: Controls

    private func showControls(width: CGFloat, height: CGFloat) {
        fixture = SessionFixture()
        screen = Screen(SessionControls(session: session) { self.calls.append("close") }.frame(width: width, height: height))
    }

    func testBar() {
        showControls(width: 400, height: 700)
        screen.press("Show Controls")
        XCTAssertTrue(session.showsControls)
        screen.waitFor("Shortcuts")
        screen.press("Disconnect")
        XCTAssertEqual(calls, ["close"])
        screen.press("Keyboard")
        XCTAssertTrue(session.isKeyboardVisible)
        screen.press("Hide Keyboard")
        XCTAssertFalse(session.isKeyboardVisible)
        screen.press("Hide Controls")
        XCTAssertFalse(session.showsControls)
        screen.press("Keyboard")
        XCTAssertTrue(session.isKeyboardVisible, "The button stays when the controls are closed")
    }

    func testGestureLessons() {
        showControls(width: 400, height: 700)
        screen.waitFor("Slide one finger on the picture")
        session.practiced(.click)
        XCTAssertEqual(session.gestureLesson, .movePointer)
        for (lesson, next) in [
            (GestureLesson.movePointer, "2 of 6"), (.scroll, "Tap to click"), (.click, "4 of 6"), (.rightClick, "Open the keyboard"),
            (.openKeyboard, "5 of 6"), (.type, "6 of 6"), (.slideOverKeys, "That is all"),
        ] {
            session.practiced(lesson)
            screen.waitFor(next)
        }
        waitUntil { fixture.timing.sleeperCount == 1 }
        fixture.timing.wake()
        waitUntil { session.gestureLesson == nil }
        XCTAssertTrue(fixture.storage.defaults.bool(forKey: "knowsControls"))
        session.desktopShown()
        XCTAssertNil(session.gestureLesson, "The person knows the gestures")
        session.repeatGestureLessons()
        screen.press("Skip")
        XCTAssertNil(session.gestureLesson)
    }

    func testSideControls() {
        showControls(width: 800, height: 400)
        screen.press("Show Controls")
        screen.press("Keyboard")
        screen.waitFor("Hide Keyboard")
        screen.waitFor("Slide one finger on the picture")
        screen.press("Hide Keyboard")
        XCTAssertFalse(session.isKeyboardVisible)
    }

    func testShortcuts() {
        fixture = SessionFixture()
        let display = Screen()
        display.window.addSubview(RemoteDisplayView(session: session))
        waitUntil { fixture.allClients.count == 1 }
        screen = Screen(VStack { 
            ShortcutsMenuItems(session: session, failure: Binding { nil } set: { self.calls.append($0 ?? "") })
         })
        func messages(_ title: String) -> [Data] {
            _ = fixture.client.take()
            screen.press(title)
            return fixture.client.take()
        }
        func shortcut(_ keysym: UInt32, _ modifiers: ModifierKey...) -> [Data] {
            modifiers.map { key($0.keysym, true) } + [key(keysym, true), key(keysym, false)]
                + modifiers.reversed().map { key($0.keysym, false) }
        }
        XCTAssertEqual(messages("Spotlight"), shortcut(Keysym.space, .command))
        XCTAssertEqual(messages("Mission Control"), shortcut(Keysym.up, .control))
        XCTAssertEqual(messages("Previous App"), shortcut(Keysym.tab, .command))
        XCTAssertEqual(messages("Lock Mac"), shortcut(0x71, .control, .command))
        XCTAssertEqual(messages("Copy"), shortcut(Keysym.c, .command))
        XCTAssertEqual(messages("Paste"), shortcut(Keysym.v, .command))
        XCTAssertEqual(calls, [])
        display.close()
    }

    func testShortcutsFailureAlert() {
        fixture = SessionFixture()
        screen = Screen(ShortcutsMenu(session: session, failure: "No text"))
        screen.answerAlert("Cannot Paste", "OK")
        screen.waitFor("Shortcuts")
    }
}

@MainActor
@Observable
private final class PhaseModel { var value = ScenePhase.active }

private struct PhaseHost: View {
    let phase: PhaseModel
    let session: RemoteSession

    var body: some View { SessionView(session: session) {}.environment(\.scenePhase, phase.value) }
}
