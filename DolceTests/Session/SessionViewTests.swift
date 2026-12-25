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
        fixture.hasHardwareKeyboard = false
        XCTAssertNil(session.gestureLesson, "Only the demo Mac shows the lessons")
        session.startGestureLessons()
        screen.waitFor("Welcome to Dolce")
        screen.press("Start")
        session.practiced(.click)
        XCTAssertFalse(session.isLessonDone, "This is not the gesture of the step")
        for (lesson, next) in [
            (GestureLesson.movePointer, "2 of 6"), (.scroll, "Tap a line in the list"), (.click, "4 of 6"), (.rightClick, "Tap the note"),
        ] {
            session.practiced(lesson)
            XCTAssertTrue(session.isLessonDone)
            XCTAssertEqual(session.gestureLesson, lesson, "The success shows first")
            waitUntil { fixture.timing.sleeperCount > 0 }
            fixture.timing.wake()
            screen.waitFor(next)
        }
        screen.press("Skip Step")
        XCTAssertTrue(session.isKeyboardVisible)
        XCTAssertEqual(session.gestureLesson, .type)
        screen.press("Skip Step")
        screen.waitFor("6 of 6")
        screen.press("Skip Step")
        screen.press("Keep Practicing")
        XCTAssertNil(session.gestureLesson)
        session.startGestureLessons()
        XCTAssertFalse(session.isKeyboardVisible, "The keyboard has its own step")
        screen.press("Not Now")
        XCTAssertEqual(calls, ["close"])
    }

    func testLessonsWithAHardwareKeyboard() {
        showControls(width: 400, height: 700)
        session.startGestureLessons()
        screen.press("Start")
        screen.waitFor("1 of 5")
        for _ in 1...4 { session.skipLesson() }
        XCTAssertEqual(session.gestureLesson, .type)
        session.skipLesson()
        XCTAssertEqual(session.gestureLesson, .finished)
        screen.press("Go to Your Macs")
        XCTAssertEqual(calls, ["close"])
    }

    func testSideControls() {
        showControls(width: 800, height: 400)
        screen.press("Show Controls")
        screen.press("Keyboard")
        screen.waitFor("Hide Keyboard")
        screen.press("Hide Keyboard")
        XCTAssertFalse(session.isKeyboardVisible)
    }

    func testShortcuts() {
        fixture = SessionFixture()
        let display = Screen()
        display.window.addSubview(RemoteDisplayView(session: session))
        waitUntil { fixture.allClients.count == 1 }
        screen = Screen(VStack { 
            ShortcutsMenuItems(session: session, failure: Binding { nil } set: { self.calls.append($0 ?? "") }, editTexts: {})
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
        session.shortcuts.shortcuts = [MacShortcut(name: "Screenshot", keysym: 0x34, modifiers: [.shift, .command])]
        screen.layOut()
        XCTAssertEqual(messages("Screenshot, ⇧⌘4"), shortcut(0x34, .command, .shift))
        XCTAssertEqual(calls, [])
        display.close()
    }

    func testDisplayPicker() throws {
        fixture = SessionFixture()
        let display = Screen()
        display.window.addSubview(RemoteDisplayView(session: session))
        waitUntil { fixture.allClients.count == 1 }
        XCTAssertFalse(session.canChooseDisplay)
        try fixture.connect()
        XCTAssertTrue(session.canChooseDisplay)
        screen = Screen(DisplayPicker(session: session))
        screen.waitFor("Asking the Mac for its displays")
        XCTAssertEqual(fixture.client.displayRequests, 1)
        fixture.timing.wake()
        screen.waitFor("The Mac did not send a list of its displays.")
        fixture.post(.displays([MacDisplay(id: 1, width: 10, height: 10, isMain: true)]))
        screen.waitFor("This Mac has only one display.")
        fixture.post(.displays([
            MacDisplay(id: 1, width: 10, height: 10, isMain: true), MacDisplay(id: 5, width: 20, height: 10, isMain: false),
        ]))
        screen.waitFor("Main Display")
        session.showDisplay(5)
        session.showDisplay(5)
        XCTAssertEqual(fixture.client.selectedDisplays, [5])
        session.connect()
        try fixture.connect()
        XCTAssertEqual(fixture.client.selectedDisplays, [5], "A new connection shows the same display")
        display.close()
    }

    func testViewOnlyButton() {
        fixture = SessionFixture()
        screen = Screen(KeyboardButton(session: session))
        session.setViewOnly(true)
        screen.press("Stop View Only")
        XCTAssertFalse(session.isViewOnly)
        screen.press("Keyboard")
        XCTAssertTrue(session.isKeyboardVisible)
    }

    func testMyShortcuts() {
        fixture = SessionFixture()
        screen = Screen(MacShortcutsView(list: session.shortcuts), size: CGSize(width: 402, height: 1200))
        screen.press("Add ⌘A")
        screen.waitFor("My Shortcuts")
        XCTAssertEqual(session.shortcuts.shortcuts.map(\.title), ["⌘A"])
        XCTAssertEqual(MacShortcutList(defaults: fixture.storage.defaults).shortcuts, session.shortcuts.shortcuts)
        XCTAssertEqual(MacShortcut(keysym: Keysym.f1 + 4, modifiers: Set(ModifierKey.allCases)).title, "⌃⌥⇧⌘F5")
        XCTAssertEqual(Set(MacShortcut.keys.map(\.keysym)).count, MacShortcut.keys.count)
    }

    func testSavedTexts() {
        fixture = SessionFixture()
        session.savedTexts.texts = [SavedText(text: "ada@example.com\nLondon"), SavedText(name: "Greeting", text: "Hello")]
        screen = Screen(SavedTextsView(list: session.savedTexts), size: CGSize(width: 402, height: 1200))
        screen.waitFor("Greeting")
        XCTAssertEqual(session.savedTexts.texts.map(\.title), ["ada@example.com", "Greeting"])
        XCTAssertEqual(SavedTextList(defaults: fixture.storage.defaults).texts, session.savedTexts.texts)
    }

    func testAppShortcuts() {
        var own = MacShortcut(name: "Comment", keysym: 0x2F)
        own.appName = "Xcode"
        var other = MacShortcut(name: "Play", keysym: 0x20, modifiers: [])
        other.appName = "Logic Pro"
        let sets = AppShortcuts.all(with: [own, other, MacShortcut()])
        XCTAssertEqual(sets.map(\.app), AppShortcuts.usual.map(\.app) + ["Logic Pro"])
        XCTAssertEqual(sets.first { $0.app == "Xcode" }?.shortcuts.last, own)
        for shortcut in AppShortcuts.usual.flatMap(\.shortcuts) {
            XCTAssertTrue(MacShortcut.keys.contains { $0.keysym == shortcut.keysym }, shortcut.title)
        }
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
