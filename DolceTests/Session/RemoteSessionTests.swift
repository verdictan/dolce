import Network
import XCTest
@testable import Dolce

@MainActor
final class RemoteSessionTests: XCTestCase {
    private var fixture: SessionFixture!
    private var screen: Screen!
    private var view: RemoteDisplayView!
    private var session: RemoteSession { fixture.session }
    private var client: FakeClient { fixture.client }

    override func tearDown() async throws {
        screen?.close()
        fixture?.close()
        (screen, fixture, view) = (nil, nil, nil)
    }

    private func start(usesHighPerformance: Bool = false) {
        fixture = SessionFixture(usesHighPerformance: usesHighPerformance)
        show()
    }

    private func show() {
        screen = Screen()
        view = RemoteDisplayView(session: fixture.session)
        view.frame = screen.window.bounds
        screen.window.addSubview(view)
        waitUntil { fixture.allClients.count == 1 }
    }

    private func key(_ keysym: UInt32, _ isDown: Bool) -> Data { ClientMessage.key(keysym, isDown: isDown) }

    // MARK: Connection

    func testNoConnectionWithoutAWindow() {
        fixture = SessionFixture()
        session.start()
        XCTAssertEqual(fixture.allClients.count, 0)
        session.savePicture()
        session.movePointer(to: CGPoint(x: 1, y: 1))
        XCTAssertEqual(session.pointer, .zero)
    }

    func testRequest() {
        start(usesHighPerformance: true)
        XCTAssertEqual(client.starts, 1)
        XCTAssertEqual(client.request.credentials.username, "ada")
        XCTAssertEqual(client.request.credentials.password, "secret")
        XCTAssertEqual(client.request.endpoint, .hostPort(host: "127.0.0.1", port: 5900))
        XCTAssertTrue(client.request.usesHighPerformance)
        XCTAssertGreaterThanOrEqual(client.request.refreshRate, 60)
        XCTAssertEqual(client.request.display, VirtualDisplay(filling: client.request.visiblePixels))
        session.start()
        XCTAssertEqual(fixture.allClients.count, 1)
    }

    func testRequestMakesTheCorrectClient() {
        var request = ClientRequest(
            endpoint: .hostPort(host: "127.0.0.1", port: 1), credentials: LoginServer.account, usesHighPerformance: true,
            display: VirtualDisplay(width: 2000, height: 1000),
            visiblePixels: CGSize(width: 1000, height: 1500), refreshRate: 60, onEvent: { _ in }
        )
        XCTAssertTrue(request.makeClient() is HighPerformanceClient)
        request.usesHighPerformance = false
        XCTAssertTrue(request.makeClient() is RFBClient)
    }

    func testConnectedDesktop() throws {
        start()
        XCTAssertTrue(session.phase.isConnecting)
        try fixture.connect()
        guard case .connected = session.phase else { return XCTFail("Not connected") }
        XCTAssertFalse(session.phase.isConnecting)
        XCTAssertEqual(session.pointer, CGPoint(x: 50, y: 30))
        fixture.post(.desktopReplaced(try FrameStore(width: 10, height: 10)), .framePresented)
        XCTAssertEqual(session.desktop?.width, 10)
        session.movePointer(to: CGPoint(x: 500, y: -5))
        XCTAssertEqual(session.pointer, CGPoint(x: 9, y: 0))
        try fixture.connect()
        XCTAssertEqual(session.pointer, CGPoint(x: 9, y: 0))
    }

    func testEventsOfAPreviousConnectionAreIgnored() throws {
        start()
        let first = client
        session.connect()
        first.request.onEvent(.ended(RFBError.timedOut))
        try fixture.connect()
        guard case .connected = session.phase else { return XCTFail("Not connected") }
        XCTAssertEqual(first.stops, 1)
    }

    func testFailure() {
        start()
        client.request.onEvent(.ended(RFBError.timedOut))
        waitUntil { if case .failed = session.phase { true } else { false } }
        guard case .failed(let message) = session.phase else { return }
        XCTAssertEqual(message, RFBError.timedOut.localizedDescription)
        XCTAssertFalse(session.isStandardFallback)
    }

    func testFallbackToStandardMode() {
        start(usesHighPerformance: true)
        XCTAssertFalse(session.isStandardFallback)
        client.request.onEvent(.ended(RFBError.highPerformanceUnsupported))
        waitUntil { fixture.allClients.count == 2 }
        XCTAssertFalse(client.request.usesHighPerformance)
        XCTAssertTrue(session.isStandardFallback)
    }

    func testALongSessionCountsForARating() throws {
        start()
        try fixture.connect()
        session.finish()
        XCTAssertEqual(fixture.storage.defaults.integer(forKey: "goodSessions"), 0)
        fixture.timing.advance(RatingRequest.minimumDuration)
        session.finish()
        XCTAssertEqual(fixture.storage.defaults.integer(forKey: "goodSessions"), 1)
    }

    func testLostVideoReconnects() throws {
        start(usesHighPerformance: true)
        try fixture.connect()
        client.request.onEvent(.ended(RFBError.noVideo))
        waitUntil { fixture.allClients.count == 2 }
        XCTAssertEqual(session.phase, .reconnecting)
        XCTAssertTrue(client.request.usesHighPerformance)
    }

    func testAKnownMacGetsTimeToWake() {
        var lifecycle = ConnectionLifecycle(usesHighPerformance: true, isKnownMac: true)
        for _ in 1...2 {
            XCTAssertEqual(lifecycle.end(with: RFBError.timedOut), .retryLater)
            XCTAssertEqual(lifecycle.wait, .sleepingMac)
        }
        XCTAssertEqual(lifecycle.end(with: RFBError.timedOut), .fail)
        lifecycle.open()
        XCTAssertEqual(lifecycle.end(with: RFBError.screenSharingOff), .fail, "This Mac is awake")
    }

    func testASessionKnowsItsMacFromAnEarlierConnection() throws {
        start()
        try fixture.connect()
        let next = RemoteSession(
            mac: session.mac, password: "", pictures: fixture.storage.pictures, defaults: fixture.storage.defaults
        )
        var lifecycle = next.lifecycle
        XCTAssertEqual(lifecycle.end(with: RFBError.timedOut), .retryLater)
    }

    func testEachReconnectionGetsAllItsRetries() {
        var lifecycle = ConnectionLifecycle(usesHighPerformance: false)
        for _ in 1...3 {
            lifecycle.pictureArrived()
            XCTAssertEqual(lifecycle.end(with: RFBError.networkLost), .reconnect)
            lifecycle.reconnect()
            for _ in 1...5 { XCTAssertEqual(lifecycle.end(with: RFBError.timedOut), .retryLater) }
        }
        XCTAssertEqual(lifecycle.end(with: RFBError.timedOut), .fail)
    }

    func testThePointerStaysOnASmallerDesktopAfterAReconnection() throws {
        start()
        try fixture.connect()
        session.movePointer(to: CGPoint(x: 99, y: 59))
        try fixture.connect(width: 40, height: 20)
        XCTAssertEqual(session.pointer, CGPoint(x: 39, y: 19))
    }

    func testABusyMacGetsEightRetries() {
        start(usesHighPerformance: true)
        for attempt in 1...8 {
            client.request.onEvent(.ended(RFBError.highPerformanceInUse))
            waitUntil { fixture.timing.sleeperCount == 1 }
            XCTAssertEqual(fixture.timing.sleeps.last, .seconds(1))
            fixture.timing.wake()
            waitUntil { fixture.allClients.count == attempt + 1 }
        }
        client.request.onEvent(.ended(RFBError.highPerformanceInUse))
        waitUntil { if case .failed = session.phase { true } else { false } }
    }

    func testARetryStopsAfterDisconnect() {
        start(usesHighPerformance: true)
        client.request.onEvent(.ended(RFBError.highPerformanceInUse))
        waitUntil { fixture.timing.sleeperCount == 1 }
        session.disconnect()
        fixture.timing.wake()
        screen.layOut()
        XCTAssertEqual(fixture.allClients.count, 1)
    }

    func testSuspendAndResume() {
        start()
        session.resume()
        XCTAssertEqual(fixture.allClients.count, 1)
        session.suspend()
        XCTAssertEqual(client.stops, 0)
        session.resume()
        XCTAssertEqual(fixture.allClients.count, 1)
    }

    func testSavePicture() throws {
        start()
        try fixture.connect()
        session.savePicture()
        waitUntil { fixture.storage.pictures[session.mac.id] != nil }
        XCTAssertEqual(fixture.storage.pictures[session.mac.id]?.size.width, 100)
    }

    // MARK: Events

    func testClipboardAndCursorEvents() throws {
        start()
        try fixture.connect()
        let shape = CursorShape(width: 1, height: 1, hotspotX: 0, hotspotY: 0, premultipliedBGRA: [1])
        fixture.post(.cursorShape(shape), .cursorPosition(x: 3, y: 4))
        XCTAssertEqual(session.cursorShape?.premultipliedBGRA, [1])
        XCTAssertEqual(session.pointer, CGPoint(x: 50, y: 30), "The start is a local move")
        fixture.timing.advance(.seconds(1))
        fixture.post(.cursorPosition(x: 3, y: 4))
        XCTAssertEqual(session.pointer, CGPoint(x: 3, y: 4))
        client.request.onEvent(.clipboard(Clipboard(text: "from the Mac")))
        waitUntil { fixture.pasteboard.string == "from the Mac" }
        let paste = [key(0xFFE9, true), key(0x76, true), key(0x76, false), key(0xFFE9, false)]
        session.paste()
        XCTAssertEqual(client.take(), paste, "The Mac has this content")
        fixture.pasteboard.string = "to the Mac"
        session.paste()
        waitUntil { fixture.timing.sleeperCount == 1 }
        XCTAssertEqual(client.take(), [AppleMessage.clipboard(Clipboard(text: "to the Mac"))])
        fixture.timing.wake()
        waitUntil { client.messages.count == paste.count }
        XCTAssertEqual(client.take(), paste)
    }

    func testADifferentMacGetsTheClipboardToo() throws {
        start()
        try fixture.connect()
        fixture.pasteboard.string = "for each Mac"
        session.paste()
        waitUntil { fixture.timing.sleeperCount == 1 }
        XCTAssertEqual(client.take(), [AppleMessage.clipboard(Clipboard(text: "for each Mac"))])

        let other = SavedMac(
            id: UUID(), name: "Mini", address: .host("127.0.0.1", port: 5900), username: "ada", usesHighPerformance: false
        )
        var second: FakeClient?
        let otherSession = RemoteSession(
            mac: other, password: "", pictures: fixture.storage.pictures, defaults: fixture.storage.defaults,
            pasteboard: fixture.pasteboard, timing: fixture.timing.timing,
            makeClient: { request in
                let client = FakeClient(request)
                second = client
                return client
            },
            hasHardwareKeyboard: { true }
        )
        let otherView = RemoteDisplayView(session: otherSession)
        otherView.frame = screen.window.bounds
        screen.window.addSubview(otherView)
        waitUntil { second != nil }
        second?.request.onEvent(.connected(name: "Mini", try FrameStore(width: 100, height: 60)))
        waitUntil { otherSession.phase == .connected }
        _ = second?.take()
        otherSession.paste()
        waitUntil { second?.messages.isEmpty == false }
        XCTAssertEqual(second?.messages.first, AppleMessage.clipboard(Clipboard(text: "for each Mac")))
        otherSession.disconnect()
        otherView.removeFromSuperview()
    }

    // MARK: Pointer

    func testPointerMessages() throws {
        start()
        try fixture.connect()
        session.movePointer(to: CGPoint(x: 5, y: 6))
        session.movePointer(to: CGPoint(x: 5, y: 6))
        session.click(.right)
        session.setButtons([])
        XCTAssertEqual(client.take(), [
            ClientMessage.pointer(x: 5, y: 6, buttons: []), ClientMessage.pointer(x: 5, y: 6, buttons: .right),
            ClientMessage.pointer(x: 5, y: 6, buttons: []),
        ])
    }

    func testScrollKeepsTheRemainder() throws {
        start()
        try fixture.connect()
        func message(_ x: Int, _ y: Int, _ phase: ScrollPhase) -> Data {
            AppleMessage.scroll(x: x, y: y, at: (50, 30), phase: phase)
        }
        session.scroll(by: .zero, phase: .began)
        session.scroll(by: CGPoint(x: 0.6, y: -0.6), phase: .changed)
        session.scroll(by: CGPoint(x: 0.6, y: -0.6), phase: .changed)
        session.scroll(by: CGPoint(x: 0.5, y: 0), phase: .ended)
        session.scroll(by: CGPoint(x: 0.5, y: 0), phase: .changed)
        XCTAssertEqual(client.take(), [message(0, 0, .began), message(1, -1, .changed), message(0, 0, .ended)])
    }

    // MARK: Keyboard

    func testTyping() {
        start()
        session.type("aB\u{7F}")
        XCTAssertEqual(client.take(), [
            key(0x61, true), key(0x61, false),
            key(0xFFE1, true), key(0x42, true), key(0x42, false), key(0xFFE1, false),
        ])
    }

    func testStickyModifiers() {
        start()
        session.toggleSticky(.command)
        XCTAssertEqual(session.stickyModifiers, [.command])
        session.press(0x63, with: [.command, .shift])
        XCTAssertEqual(session.stickyModifiers, [])
        XCTAssertEqual(client.take(), [
            key(0xFFE9, true), key(0xFFE1, true), key(0x63, true), key(0x63, false), key(0xFFE1, false), key(0xFFE9, false),
        ])
        session.toggleSticky(.option)
        session.toggleSticky(.option)
        XCTAssertEqual(session.stickyModifiers, [])
        XCTAssertEqual(client.take(), [key(0xFFE7, true), key(0xFFE7, false)])
    }

    func testDictationTypesOnlyFinalWords() throws {
        start()
        try fixture.connect()
        session.toggleSticky(.command)
        _ = fixture.client.take()
        session.toggleDictation()
        waitUntil { session.dictation.phase == .listening }
        fixture.listener.hear("hy", isFinal: false)
        waitUntil { session.dictation.heard == "hy" }
        XCTAssertEqual(fixture.client.take(), [])
        fixture.listener.hear("hi", isFinal: true)
        waitUntil { session.dictation.heard.isEmpty }
        XCTAssertEqual(fixture.client.take(), [
            key(ModifierKey.command.keysym, false), key(0x68, true), key(0x68, false), key(0x69, true), key(0x69, false),
        ])
        session.toggleDictation()
        waitUntil { !session.dictation.isOn }
        XCTAssertNil(session.dictation.failure)
    }

    func testDictationEndsWithTheSession() throws {
        start()
        session.toggleDictation()
        XCTAssertFalse(session.dictation.isOn, "There is no Mac yet")
        try fixture.connect()
        session.toggleDictation()
        session.setViewOnly(true)
        XCTAssertFalse(session.dictation.isOn)
        session.toggleDictation()
        XCTAssertFalse(session.dictation.isOn)
    }

    func testDictationFailure() throws {
        start()
        try fixture.connect()
        session.toggleDictation()
        fixture.listener.fail(DictationError.noMicrophone)
        waitUntil { !session.dictation.isOn }
        XCTAssertEqual(session.dictation.failure, DictationError.noMicrophone.localizedDescription)
    }

    func testSharedTextWaitsForItsMac() throws {
        fixture = SessionFixture()
        try fixture.inbox.add(SharedContent(mac: UUID(), text: "for a different Mac"))
        try fixture.inbox.add(SharedContent(mac: session.mac.id, text: "https://example.com"))
        show()
        fixture.client.request.onEvent(.connected(name: "Studio", try FrameStore(width: 100, height: 60)))
        waitUntil { session.files.notice == .readyToPaste }
        XCTAssertTrue(fixture.client.take().contains(AppleMessage.clipboard(Clipboard(text: "https://example.com"))))
        XCTAssertEqual(fixture.inbox.contents().map(\.text), ["for a different Mac"])
        fixture.pasteboard.string = "older"
        session.files.dismissNotice()
        XCTAssertNil(session.files.notice)
    }

    func testPasteOfSharedContentKeepsTheMacClipboard() throws {
        fixture = SessionFixture()
        fixture.pasteboard.string = "on this device"
        try fixture.inbox.add(SharedContent(mac: session.mac.id, text: "shared"))
        show()
        fixture.client.request.onEvent(.connected(name: "Studio", try FrameStore(width: 100, height: 60)))
        waitUntil { session.files.notice == .readyToPaste }
        _ = fixture.client.take()
        session.pasteSharedContent()
        XCTAssertEqual(fixture.client.take(), [
            key(ModifierKey.command.keysym, true), key(Keysym.v, true), key(Keysym.v, false), key(ModifierKey.command.keysym, false),
        ])
    }

    func testSharedFilesGoToTheMac() throws {
        fixture = SessionFixture()
        let content = SharedContent(mac: session.mac.id)
        for (index, name) in ["Plan.txt", "Plan.txt"].enumerated() {
            try Data("plan \(index)".utf8).write(to: fixture.inbox.makeFolder(for: content.id, index: index).appending(path: name))
        }
        XCTAssertEqual(fixture.inbox.contents(), [], "The files are not complete")
        try fixture.inbox.add(content)
        XCTAssertEqual(fixture.inbox.files(of: content).count, 2)
        show()
        fixture.client.request.onEvent(.connected(name: "Studio", try FrameStore(width: 100, height: 60)))
        waitUntil { session.files.notice == .readyToPaste }
        for index in 0...1 {
            XCTAssertTrue(fixture.client.messages.contains { $0.range(of: Data("plan \(index)".utf8)) != nil })
        }
        XCTAssertEqual(fixture.inbox.contents(), [])
    }

    func testSharedContentAsksForItsMacOneTime() throws {
        fixture = SessionFixture()
        let (first, second) = (UUID(), UUID())
        try fixture.inbox.add(SharedContent(mac: first, date: .now - 60, text: "a"))
        try fixture.inbox.add(SharedContent(mac: second, text: "b"))
        XCTAssertEqual(fixture.inbox.takeRequest(), second)
        XCTAssertNil(fixture.inbox.takeRequest())
        XCTAssertEqual(fixture.inbox.contents().map(\.mac), [first, second])
        XCTAssertEqual(fixture.inbox.contents(at: .now + 25 * 60 * 60), [])
        XCTAssertEqual(fixture.inbox.contents(), [], "Old contents go away")
    }

    func testViewOnlySendsNothing() throws {
        start()
        try fixture.connect()
        session.setKey(Keysym.c, isDown: true)
        session.setButtons(.left)
        _ = fixture.client.take()
        session.setViewOnly(true)
        XCTAssertEqual(fixture.client.take().count, 2, "The key and the button go up first")
        session.press(Keysym.c)
        session.movePointer(to: .zero)
        session.click(.left)
        session.scroll(by: CGPoint(x: 9, y: 9), phase: .changed)
        session.paste()
        session.copyFiles()
        session.drop([NSItemProvider()], at: .zero)
        XCTAssertEqual(fixture.client.take(), [])
        session.setViewOnly(false)
        session.click(.left)
        XCTAssertEqual(fixture.client.take().count, 2)
    }

    func testADropClicksAndSendsTheFiles() throws {
        start()
        try fixture.connect()
        let file = fixture.storage.directory.appending(path: "Plan.pdf")
        try FileManager.default.createDirectory(at: fixture.storage.directory, withIntermediateDirectories: true)
        try Data("plan".utf8).write(to: file)
        let provider = try XCTUnwrap(NSItemProvider(contentsOf: file))
        provider.suggestedName = "Plan"
        XCTAssertTrue(provider.isDroppable)
        session.drop([provider], at: CGPoint(x: 7, y: 8))
        XCTAssertEqual(Array(fixture.client.messages.prefix(3)), [
            ClientMessage.pointer(x: 7, y: 8, buttons: []), ClientMessage.pointer(x: 7, y: 8, buttons: .left),
            ClientMessage.pointer(x: 7, y: 8, buttons: []),
        ])
        waitUntil { fixture.client.messages.contains { $0.range(of: Data("Plan.pdf".utf8)) != nil } }
    }

    func testDisconnectReleasesTheKeys() {
        start()
        session.toggleSticky(.control)
        _ = client.take()
        session.disconnect()
        XCTAssertEqual(client.take(), [key(0xFFE3, false)])
        XCTAssertEqual(session.stickyModifiers, [])
    }

    // MARK: Settings

    func testDefaultClientFactory() {
        fixture = SessionFixture()
        screen = Screen()
        let real = RemoteSession(
            mac: session.mac, password: "", pictures: fixture.storage.pictures, defaults: fixture.storage.defaults
        )
        let view = RemoteDisplayView(session: real)
        screen.window.addSubview(view)
        real.connect()
        real.disconnect()
        XCTAssertTrue(real.phase.isConnecting)
    }

    func testSystemTiming() async {
        let start = Timing.system.now()
        await Timing.system.sleep(.milliseconds(1))
        XCTAssertGreaterThanOrEqual(Timing.system.now() - start, .milliseconds(1))
    }
}
