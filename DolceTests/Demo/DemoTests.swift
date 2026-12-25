import XCTest
@testable import Dolce

final class DemoTests: XCTestCase {
    private var log: EventLog!
    private var client: DemoClient!

    override func setUp() {
        let log = EventLog()
        self.log = log
        client = DemoClient(ClientRequest(
            endpoint: SavedMac.demo.address.endpoint, credentials: LoginServer.account, usesHighPerformance: false,
            display: VirtualDisplay(width: 2000, height: 1200), visiblePixels: CGSize(width: 2000, height: 1200),
            refreshRate: 60, onEvent: log.post
        ))
        client.start()
    }

    override func tearDown() {
        client.stop()
        (client, log) = (nil, nil)
    }

    private func start() throws -> FrameStore {
        guard case .connected(_, let desktop) = try log.next(), let store = desktop as? FrameStore else { throw RFBError.noVideo }
        guard case .cursorShape = try log.next() else { throw RFBError.noVideo }
        try log.expectFrame()
        return store
    }

    private func press(_ keysym: UInt32) {
        client.send(ClientMessage.key(keysym, isDown: true))
        client.send(ClientMessage.key(keysym, isDown: false))
    }

    func testTypeCopyAndPaste() throws {
        let store = try start()
        let before = readPixels(store.texture)
        for keysym in [0x48, 0x69, 0x78, Keysym.backspace, 0x0100_4E2D] { press(keysym) }
        while true { if case .framePresented = try log.next() { break } }
        XCTAssertNotEqual(readPixels(store.texture), before)
        client.send(AppleMessage.clipboard(Clipboard(text: "!")))
        client.send(ClientMessage.key(ModifierKey.command.keysym, isDown: true))
        press(Keysym.v)
        press(Keysym.c)
        while true {
            guard case .clipboard(let clipboard) = try log.next() else { continue }
            return XCTAssertEqual(clipboard, Clipboard(text: "Hi中!"))
        }
    }

    func testANewDisplayAndTheTextPointer() throws {
        _ = try start()
        client.setDisplay(VirtualDisplay(width: 1600, height: 2400))
        guard case .desktopReplaced(let desktop) = try log.next() else { return XCTFail("No new desktop") }
        XCTAssertEqual([desktop.width, desktop.height], [1600, 2400])
        try log.expectFrame()
        client.sendPointer(x: 800, y: 600, buttons: [])
        guard case .cursorShape(let shape) = try log.next() else { return XCTFail("No pointer shape") }
        XCTAssertTrue(shape.isTextPointer)
        XCTAssertFalse(CursorShape.arrow.isTextPointer)
    }

    func testWindowsMenuAndList() {
        var desktop = DemoDesktop(size: CGSize(width: 1000, height: 600))
        let title = CGPoint(x: 100, y: 70)
        XCTAssertFalse(desktop.pointerChanged(to: title, buttons: []))
        XCTAssertTrue(desktop.pointerChanged(to: title, buttons: .left))
        XCTAssertTrue(desktop.pointerChanged(to: CGPoint(x: 100, y: 370), buttons: .left))
        XCTAssertFalse(desktop.pointerChanged(to: CGPoint(x: 100, y: 200), buttons: []))
        XCTAssertFalse(desktop.isPointerOverText, "The window moved down")
        desktop.type("a")
        XCTAssertTrue(desktop.pointerChanged(to: CGPoint(x: 100, y: 200), buttons: .right))
        XCTAssertTrue(desktop.pointerChanged(to: CGPoint(x: 110, y: 250), buttons: .left))
        XCTAssertEqual(desktop.note, "", "The second command clears the note")
    }

    func testAStepNeedsAReactionOfTheDemoMac() {
        var desktop = DemoDesktop(size: CGSize(width: 1000, height: 600))
        let (note, list) = (CGPoint(x: 100, y: 200), CGPoint(x: 800, y: 200))
        _ = desktop.pointerChanged(to: note, buttons: [])
        desktop.scroll(by: -50)
        XCTAssertNil(desktop.takePracticedLesson(), "The note does not scroll")
        _ = desktop.pointerChanged(to: list, buttons: [])
        desktop.scroll(by: 50)
        XCTAssertNil(desktop.takePracticedLesson(), "The list is at its start")
        desktop.scroll(by: -50)
        XCTAssertEqual(desktop.takePracticedLesson(), .scroll)
        _ = desktop.pointerChanged(to: list, buttons: .left)
        XCTAssertEqual(desktop.takePracticedLesson(), .click)
        _ = desktop.pointerChanged(to: list, buttons: .right)
        XCTAssertEqual(desktop.takePracticedLesson(), .rightClick)
        desktop.type("a")
        XCTAssertEqual(desktop.takePracticedLesson(), .type)
        XCTAssertNil(desktop.takePracticedLesson())
    }
}
