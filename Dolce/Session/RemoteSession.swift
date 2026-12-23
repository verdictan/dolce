import SwiftUI

@MainActor
@Observable
final class RemoteSession: Identifiable {
    enum Phase: Equatable {
        case connecting
        case connected
        /// The last picture stays on the screen.
        case reconnecting
        case failed(String)

        var isConnecting: Bool { self == .connecting || self == .reconnecting }
        var showsDesktop: Bool { self == .connected || self == .reconnecting }
    }

    private static let maximumBusyRetries = 8
    private static let maximumReconnectRetries = 5
    private static let localPointerPriority: Duration = .milliseconds(500)

    let mac: SavedMac
    private(set) var phase = Phase.connecting
    private(set) var stickyModifiers: Set<ModifierKey> = []
    var isKeyboardVisible = false { didSet { display?.keyboardVisibilityChanged() } }
    var showsControls = false
    var usesFullTrackpad: Bool {
        didSet { defaults.set(usesFullTrackpad, forKey: "usesFullTrackpad") }
    }
    private(set) var usesHighPerformance: Bool
    /// The black area below the picture, until the person uses it for the first time.
    private(set) var trackpadHintArea: CGRect?
    var lastPicture: UIImage? { pictures[mac.id] }
    var isStandardFallback: Bool { mac.usesHighPerformance && !usesHighPerformance }

    @ObservationIgnored weak var display: RemoteDisplayView?
    @ObservationIgnored private(set) var desktop: (any Desktop)?
    @ObservationIgnored private(set) var cursorShape: CursorShape?
    @ObservationIgnored private(set) var pointer = CGPoint.zero
    @ObservationIgnored private(set) var buttons: PointerButtons = []
    @ObservationIgnored let pasteboard: UIPasteboard
    @ObservationIgnored let timing: Timing
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let makeClient: (ClientRequest) -> any RemoteClient
    @ObservationIgnored private let password: String
    @ObservationIgnored private let pictures: MacPictures
    @ObservationIgnored private var knowsTrackpad: Bool
    @ObservationIgnored private var client: (any RemoteClient)?
    @ObservationIgnored private var events: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var heldKeys: Set<UInt32> = []
    @ObservationIgnored private var scrollRemainder = CGPoint.zero
    @ObservationIgnored private var lastLocalMove: ContinuousClock.Instant
    @ObservationIgnored private var isSuspended = false
    @ObservationIgnored private var busyRetries = 0
    @ObservationIgnored private var reconnectRetries = 0

    init(
        mac: SavedMac, password: String, pictures: MacPictures, defaults: UserDefaults = .standard,
        pasteboard: UIPasteboard = .general, timing: Timing = .system,
        makeClient: @escaping (ClientRequest) -> any RemoteClient = { $0.makeClient() }
    ) {
        self.defaults = defaults
        self.pasteboard = pasteboard
        self.timing = timing
        self.makeClient = makeClient
        lastLocalMove = timing.now()
        self.mac = mac
        self.password = password
        self.pictures = pictures
        usesHighPerformance = mac.usesHighPerformance
        usesFullTrackpad = defaults.bool(forKey: "usesFullTrackpad")
        knowsTrackpad = defaults.bool(forKey: "knowsTrackpad")
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        connect()
    }

    func connect() {
        guard let window = display?.window, let screen = window.windowScene?.screen else { return }
        disconnect()
        if phase != .reconnecting { phase = .connecting }
        let current = generation
        let credentials = Credentials(username: mac.username, password: password)
        let (stream, continuation) = AsyncStream.makeStream(of: RFBEvent.self)
        let onEvent: @Sendable (RFBEvent) -> Void = { continuation.yield($0) }
        let picturePixels = SessionLayout.landscapePicture(in: window.bounds.size, insets: window.safeAreaInsets)
            .applying(CGAffineTransform(scaleX: screen.nativeScale, y: screen.nativeScale))
        let client = makeClient(ClientRequest(
            endpoint: mac.address.endpoint, credentials: credentials, usesHighPerformance: usesHighPerformance,
            picturePixels: picturePixels, refreshRate: max(60, screen.maximumFramesPerSecond), onEvent: onEvent
        ))
        self.client = client
        events = Task { [weak self] in
            for await event in stream { self?.handle(event, generation: current) }
        }
        client.start()
    }

    func disconnect() {
        generation += 1
        releaseAllKeys()
        setButtons([])
        client?.stop()
        client = nil
        events?.cancel()
        events = nil
    }

    func suspend() {
        isSuspended = true
        disconnect()
    }

    func resume() {
        guard isSuspended else { return }
        isSuspended = false
        reconnectRetries = 0
        if phase == .connected { phase = .reconnecting }
        display?.setNeedsRender()
        connect()
    }

    func savePicture() {
        guard let desktop, let display else { return }
        Task { [pictures, id = mac.id] in
            guard let picture = await display.picture(of: desktop) else { return }
            await pictures.save(picture, for: id)
        }
    }

    func showTrackpadHint(in area: CGRect?) {
        let shown = knowsTrackpad ? nil : area
        if shown != trackpadHintArea { trackpadHintArea = shown }
    }

    func trackpadUsed() {
        guard !knowsTrackpad else { return }
        knowsTrackpad = true
        defaults.set(true, forKey: "knowsTrackpad")
        trackpadHintArea = nil
    }

    private func retryLater() {
        let current = generation
        Task { [weak self, timing] in
            await timing.sleep(.seconds(1))
            guard let self, current == generation else { return }
            connect()
        }
    }

    private func handle(_ event: RFBEvent, generation: Int) {
        guard generation == self.generation else { return }
        switch event {
        case .connected(_, let newDesktop):
            desktop = newDesktop
            if pointer == .zero { pointer = CGPoint(x: newDesktop.width / 2, y: newDesktop.height / 2) }
            phase = .connected
            busyRetries = 0
            display?.desktopChanged()
        case .desktopReplaced(let newDesktop):
            desktop = newDesktop
            display?.desktopChanged()
        case .framePresented:
            display?.setNeedsRender()
        case .cursorShape(let shape):
            cursorShape = shape
            display?.cursorChanged()
        case .cursorPosition(let x, let y):
            guard timing.now() - lastLocalMove > Self.localPointerPriority else { return }
            pointer = CGPoint(x: x, y: y)
            display?.pointerMoved()
        case .clipboard(let text):
            pasteboard.string = text
        case .ended(RFBError.highPerformanceInUse) where busyRetries < Self.maximumBusyRetries:
            // The Mac needs a few seconds to close a previous session.
            busyRetries += 1
            disconnect()
            retryLater()
        case .ended(let error as RFBError)
            where phase == .reconnecting && error.isNetworkFailure && reconnectRetries < Self.maximumReconnectRetries:
            // After the device wakes, its network needs a few seconds.
            reconnectRetries += 1
            disconnect()
            retryLater()
        case .ended(let error as RFBError)
            where phase.isConnecting && usesHighPerformance && error.isHighPerformanceUnavailable:
            busyRetries = 0
            usesHighPerformance = false
            connect()
        case .ended(let error):
            busyRetries = 0
            disconnect()
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: Pointer

    func movePointer(to point: CGPoint) {
        guard let desktop else { return }
        let target = CGPoint(
            x: min(max(point.x, 0), CGFloat(desktop.width - 1)),
            y: min(max(point.y, 0), CGFloat(desktop.height - 1))
        )
        lastLocalMove = timing.now()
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

    func scroll(by delta: CGPoint, phase: ScrollPhase) {
        scrollRemainder.x += delta.x
        scrollRemainder.y += delta.y
        let (x, y) = (scrollRemainder.x.rounded(.towardZero), scrollRemainder.y.rounded(.towardZero))
        guard x != 0 || y != 0 || phase == .began || phase == .ended else { return }
        scrollRemainder = phase == .ended ? .zero : CGPoint(x: scrollRemainder.x - x, y: scrollRemainder.y - y)
        client?.send(AppleMessage.scroll(
            x: Int(x), y: Int(y), at: (Int(pointer.x), Int(pointer.y)), phase: phase
        ))
    }

    private func sendPointer(_ buttons: PointerButtons) {
        client?.sendPointer(x: Int(pointer.x), y: Int(pointer.y), buttons: buttons)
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
            let character = applyStickyOption(to: scalar)
            guard let keysym = Keysym.character(character) else { continue }
            press(keysym, with: Keysym.needsShift(character) ? [.shift] : [])
        }
    }

    func applyStickyOption(to scalar: Unicode.Scalar) -> Unicode.Scalar {
        guard stickyModifiers.contains(.option), stickyModifiers.isDisjoint(with: [.command, .control]) else { return scalar }
        return OptionCharacters.character(for: scalar) ?? scalar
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
        client?.send(AppleMessage.clipboard(text))
    }
}
