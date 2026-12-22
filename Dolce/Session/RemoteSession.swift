import Network
import SwiftUI

enum PointerMode: String, CaseIterable, Identifiable {
    case trackpad, touch

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .trackpad: "Trackpad"
        case .touch: "Direct Touch"
        }
    }

    var symbolName: String {
        switch self {
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .touch: "hand.tap"
        }
    }
}

@MainActor
@Observable
final class RemoteSession: Identifiable {
    enum Phase {
        case connecting
        case connected
        case failed(String)
    }

    private static let scrollStep: CGFloat = 10
    private static let localPointerPriority: Duration = .milliseconds(500)

    let mac: SavedMac
    private(set) var phase = Phase.connecting
    private(set) var stickyModifiers: Set<ModifierKey> = []
    var isKeyboardVisible = false { didSet { display?.keyboardVisibilityChanged() } }
    var pointerMode: PointerMode {
        didSet { UserDefaults.standard.set(pointerMode.rawValue, forKey: "pointerMode") }
    }
    var usesWideColor: Bool {
        didSet {
            UserDefaults.standard.set(!usesWideColor, forKey: "usesStandardColor")
            display?.colorSpaceChanged()
        }
    }

    @ObservationIgnored weak var display: RemoteDisplayView?
    @ObservationIgnored private(set) var frameStore: FrameStore?
    @ObservationIgnored private(set) var cursorShape: CursorShape?
    @ObservationIgnored private(set) var pointer = CGPoint.zero
    @ObservationIgnored private(set) var buttons: PointerButtons = []
    @ObservationIgnored private let password: String
    @ObservationIgnored private var client: RFBClient?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var heldKeys: Set<UInt32> = []
    @ObservationIgnored private var scrollRemainder = CGPoint.zero
    @ObservationIgnored private var lastLocalMove = ContinuousClock.now
    @ObservationIgnored private var isSuspended = false

    init(mac: SavedMac, password: String) {
        self.mac = mac
        self.password = password
        let defaults = UserDefaults.standard
        pointerMode = defaults.string(forKey: "pointerMode").flatMap(PointerMode.init)
            ?? (UIDevice.current.userInterfaceIdiom == .pad ? .touch : .trackpad)
        usesWideColor = !defaults.bool(forKey: "usesStandardColor")
    }

    func connect() {
        disconnect()
        phase = .connecting
        let current = generation
        let client = RFBClient(
            endpoint: mac.address.endpoint,
            credentials: Credentials(username: mac.username, password: password)
        ) { [weak self] event in
            DispatchQueue.main.async { self?.handle(event, generation: current) }
        }
        self.client = client
        client.start()
    }

    func disconnect() {
        generation += 1
        releaseAllKeys()
        setButtons([])
        client?.stop()
        client = nil
    }

    func suspend() {
        isSuspended = true
        disconnect()
    }

    func resume() {
        guard isSuspended else { return }
        isSuspended = false
        connect()
    }

    private func handle(_ event: RFBEvent, generation: Int) {
        guard generation == self.generation else { return }
        switch event {
        case .connected(_, let store):
            let isReconnection = frameStore?.width == store.width && frameStore?.height == store.height
            frameStore = store
            if !isReconnection { pointer = CGPoint(x: store.width / 2, y: store.height / 2) }
            phase = .connected
            display?.desktopChanged()
        case .desktopReplaced(let store):
            frameStore = store
            display?.desktopChanged()
        case .framePresented:
            display?.setNeedsRender()
        case .cursorShape(let shape):
            cursorShape = shape
            display?.cursorChanged()
        case .cursorPosition(let x, let y):
            guard ContinuousClock.now - lastLocalMove > Self.localPointerPriority else { return }
            pointer = CGPoint(x: x, y: y)
            display?.pointerMoved()
        case .clipboard(let text):
            UIPasteboard.general.string = text
        case .ended(let error):
            disconnect()
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: Pointer

    func movePointer(to point: CGPoint) {
        guard let frameStore else { return }
        let target = CGPoint(
            x: min(max(point.x, 0), CGFloat(frameStore.width - 1)),
            y: min(max(point.y, 0), CGFloat(frameStore.height - 1))
        )
        lastLocalMove = .now
        guard target != pointer else { return }
        pointer = target
        sendPointer(buttons)
        display?.pointerMoved()
    }

    func setButtons(_ newButtons: PointerButtons) {
        guard newButtons != buttons else { return }
        let isRelease = newButtons.isEmpty
        buttons = newButtons
        sendPointer(newButtons)
        if isRelease { releaseStickyModifiers() }
    }

    func click(_ button: PointerButtons) {
        setButtons(button)
        setButtons([])
    }

    func scroll(by delta: CGPoint) {
        scrollRemainder.x += delta.x
        scrollRemainder.y += delta.y
        emitScroll(&scrollRemainder.y, positive: .scrollUp, negative: .scrollDown)
        emitScroll(&scrollRemainder.x, positive: .scrollLeft, negative: .scrollRight)
    }

    private func emitScroll(_ remainder: inout CGFloat, positive: PointerButtons, negative: PointerButtons) {
        while abs(remainder) >= Self.scrollStep {
            sendPointer(buttons.union(remainder > 0 ? positive : negative))
            sendPointer(buttons)
            remainder -= remainder > 0 ? Self.scrollStep : -Self.scrollStep
        }
    }

    private func sendPointer(_ buttons: PointerButtons) {
        client?.send(ClientMessage.pointer(x: Int(pointer.x), y: Int(pointer.y), buttons: buttons))
    }

    // MARK: Keyboard

    func setKey(_ keysym: UInt32, isDown: Bool) {
        if isDown { heldKeys.insert(keysym) } else { heldKeys.remove(keysym) }
        client?.send(ClientMessage.key(keysym, isDown: isDown))
    }

    func press(_ keysym: UInt32, with modifiers: [ModifierKey] = []) {
        let added = modifiers.filter { !heldKeys.contains($0.keysym) }
        added.forEach { setKey($0.keysym, isDown: true) }
        setKey(keysym, isDown: true)
        setKey(keysym, isDown: false)
        added.reversed().forEach { setKey($0.keysym, isDown: false) }
        releaseStickyModifiers()
    }

    func type(_ text: String) {
        for scalar in text.unicodeScalars {
            guard let keysym = Keysym.character(scalar) else { continue }
            press(keysym, with: Keysym.needsShift(scalar) ? [.shift] : [])
        }
    }

    func toggleSticky(_ modifier: ModifierKey) {
        let isDown = stickyModifiers.insert(modifier).inserted
        if !isDown { stickyModifiers.remove(modifier) }
        setKey(modifier.keysym, isDown: isDown)
    }

    func releaseStickyModifiers() {
        guard !stickyModifiers.isEmpty else { return }
        stickyModifiers.forEach { setKey($0.keysym, isDown: false) }
        stickyModifiers = []
    }

    func releaseAllKeys() {
        heldKeys.forEach { client?.send(ClientMessage.key($0, isDown: false)) }
        heldKeys = []
        stickyModifiers = []
    }

    func sendClipboard(_ text: String) {
        client?.send(ClientMessage.clipboard(text))
    }
}
