import OSLog
import SwiftUI

@MainActor
@Observable
final class RemoteSession: Identifiable {
    /// The Mac needs a moment to store the clipboard before it can paste.
    private static let pasteDelay: Duration = .milliseconds(200)
    /// The Mac does not tell when it has written the last file.
    private static let filePasteDelay: Duration = .milliseconds(500)
    private static let clipboardAnswerTimeout: Duration = .seconds(3)
    private static let answerTimeout: Duration = .seconds(8)
    private static let localPointerPriority: Duration = .milliseconds(500)
    private static let log = Logger(subsystem: "dolce", category: "session")

    let mac: SavedMac
    let files: FileExchange
    let measurements = SessionMeasurements()
    private(set) var lifecycle: ConnectionLifecycle {
        didSet {
            guard lifecycle.phase != oldValue.phase || lifecycle.wait != oldValue.wait else { return }
            Self.log.info(
                "State: \(String(describing: oldValue.phase), privacy: .public) to \(String(describing: self.lifecycle.phase), privacy: .public), waits for \(String(describing: self.lifecycle.wait), privacy: .public)"
            )
        }
    }
    var phase: ConnectionLifecycle.Phase { lifecycle.phase }
    var usesHighPerformance: Bool { lifecycle.usesHighPerformance }
    private(set) var stickyModifiers: Set<ModifierKey> = []
    var isKeyboardVisible = false { didSet { display?.keyboardVisibilityChanged() } }
    var showsControls = false
    var usesFullTrackpad: Bool {
        didSet { defaults.set(usesFullTrackpad, forKey: "usesFullTrackpad") }
    }
    var rightClicksWithPencilTap: Bool {
        didSet { defaults.set(rightClicksWithPencilTap, forKey: "rightClicksWithPencilTap") }
    }
    /// The black area below the picture, until the person uses it for the first time.
    private(set) var trackpadHintArea: CGRect?
    private(set) var scrollStripArea: CGRect?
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
    /// The Mac already has this version of the clipboard. Thus, a paste does not ask the person again.
    @ObservationIgnored private var sharedClipboardVersion: Int? {
        didSet { defaults.set(sharedClipboardVersion, forKey: "sharedClipboardVersion") }
    }
    /// The Mac sends each new clipboard back.
    @ObservationIgnored private var sentClipboard: Clipboard?
    @ObservationIgnored private var onClipboardStored: (() -> Void)?
    @ObservationIgnored private var isWaitingForPaths = false
    @ObservationIgnored private var client: (any RemoteClient)?
    @ObservationIgnored private var events: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var heldKeys: Set<UInt32> = []
    @ObservationIgnored private var scrollRemainder = CGPoint.zero
    @ObservationIgnored private var lastLocalMove: ContinuousClock.Instant
    @ObservationIgnored private let backgroundTime = BackgroundTime()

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
        files = FileExchange(timing: timing)
        self.mac = mac
        self.password = password
        self.pictures = pictures
        lifecycle = ConnectionLifecycle(usesHighPerformance: mac.usesHighPerformance)
        usesFullTrackpad = defaults.bool(forKey: "usesFullTrackpad")
        rightClicksWithPencilTap = defaults.bool(forKey: "rightClicksWithPencilTap")
        knowsTrackpad = defaults.bool(forKey: "knowsTrackpad")
        sharedClipboardVersion = defaults.object(forKey: "sharedClipboardVersion") as? Int
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        connect()
    }

    func connect() {
        guard let window = display?.window, let screen = window.windowScene?.screen else { return }
        disconnect()
        lifecycle.open()
        measurements.connectionBegan(at: timing.now())
        Self.log.info("Connecting in \(self.usesHighPerformance ? "High Performance" : "Standard", privacy: .public) mode")
        let current = generation
        let credentials = Credentials(username: mac.username, password: password)
        let (stream, continuation) = AsyncStream.makeStream(of: RFBEvent.self)
        let onEvent: @Sendable (RFBEvent) -> Void = { continuation.yield($0) }
        let picturePixels = SessionLayout.landscapePicture(in: window.bounds.size, insets: window.safeAreaInsets)
            .applying(CGAffineTransform(scaleX: screen.nativeScale, y: screen.nativeScale))
        let visibleArea = SessionLayout.pictureArea(
            in: window.bounds.size, insets: window.safeAreaInsets, isKeyboardVisible: isKeyboardVisible
        )
        let displayScale = window.traitCollection.displayScale
        let client = makeClient(ClientRequest(
            endpoint: mac.address.endpoint, credentials: credentials, usesHighPerformance: usesHighPerformance,
            picturePixels: picturePixels,
            visiblePixels: CGSize(width: visibleArea.width * displayScale, height: visibleArea.height * displayScale),
            refreshRate: max(60, screen.maximumFramesPerSecond), onEvent: onEvent
        ))
        self.client = client
        events = Task { [weak self] in
            for await event in stream { self?.handle(event, generation: current) }
        }
        client.start()
    }

    func disconnect() {
        generation += 1
        if lifecycle.isWaitingForPicture { lifecycle.close() }
        files.interrupt()
        sentClipboard = nil
        onClipboardStored = nil
        isWaitingForPaths = false
        releaseAllKeys()
        setButtons([])
        client?.stop()
        client = nil
        events?.cancel()
        events = nil
    }

    /// The connection stays open until iOS stops the app. Thus, a short visit to a different app needs no new login.
    func suspend() {
        guard lifecycle.suspend() else { return }
        Self.log.info("The app is in the background")
        releaseAllKeys()
        setButtons([])
        backgroundTime.begin { [weak self] in self?.disconnect() }
    }

    func resume() {
        guard lifecycle.resume() else { return }
        Self.log.info("The app is active again")
        backgroundTime.end()
        display?.setNeedsRender()
        guard client != nil else { return reconnect() }
        if phase == .connected { checkConnection() }
    }

    private func reconnect() {
        lifecycle.reconnect()
        measurements.reconnected()
        Self.log.info("Reconnecting")
        connect()
    }

    private func checkConnection() {
        lifecycle.waitForPicture()
        if !usesHighPerformance, let desktop {
            let screen = PixelRectangle(x: 0, y: 0, width: desktop.texture.width, height: desktop.texture.height)
            client?.send(ClientMessage.updateRequest(screen))
            client?.send(AppleMessage.pushUpdates(of: screen, everyMicroseconds: 0))
        }
        let current = generation
        Task { [weak self, timing] in
            await timing.sleep(Self.answerTimeout)
            guard let self, current == generation, lifecycle.isSilent else { return }
            reconnect()
        }
    }

    func showPicture(atScale scale: CGFloat) { client?.setPictureScale(Double(scale)) }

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

    func showScrollStrip(in area: CGRect?) {
        if area != scrollStripArea { scrollStripArea = area }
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
            lifecycle.pictureArrived()
            let seconds = measurements.pictureArrived(at: timing.now(), through: client?.interface) ?? 0
            Self.log.info(
                "Connected: \(newDesktop.texture.width) x \(newDesktop.texture.height) pixels, first picture after \(seconds, format: .fixed(precision: 2)) s"
            )
            display?.desktopChanged()
        case .desktopReplaced(let newDesktop):
            desktop = newDesktop
            display?.desktopChanged()
        case .framePresented:
            if lifecycle.isWaitingForPicture { lifecycle.frameArrived() }
            measurements.frameShown()
            display?.setNeedsRender()
        case .videoStatistics(let statistics):
            measurements.received(statistics)
            Self.log.debug(
                "Video: \(statistics.megabitsPerSecond, format: .fixed(precision: 1)) Mbit/s, \(statistics.lossPercent, format: .fixed(precision: 1))% lost, \(statistics.addedDelay * 1000, format: .fixed(precision: 0)) ms added delay, \(statistics.keyFrameRequests) repairs"
            )
        case .cursorShape(let shape):
            cursorShape = shape
            display?.cursorChanged()
        case .cursorPosition(let x, let y):
            guard timing.now() - lastLocalMove > Self.localPointerPriority else { return }
            pointer = CGPoint(x: x, y: y)
            display?.pointerMoved()
        case .clipboard(let clipboard):
            receive(clipboard)
        case .fileTransfer(let transfer, let update):
            files.handle(transfer, update)
        case .ended(let error):
            let recovery = lifecycle.end(with: error)
            Self.log.notice(
                "The connection ended: \(String(describing: error), privacy: .public). Next: \(String(describing: recovery), privacy: .public)"
            )
            switch recovery {
            case .close:
                disconnect()
            case .reconnect:
                reconnect()
            case .retryLater:
                disconnect()
                retryLater()
            case .connect:
                connect()
            case .fail:
                disconnect()
                measurements.connectionFailed()
            }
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
            if stickyModifiers.contains(.command), scalar == "v" || scalar == "V" {
                paste(with: Array(stickyModifiers))
                continue
            }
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

    // MARK: Clipboard

    func copy() { press(Keysym.c, with: [.command]) }

    /// The Mac does not send files with its clipboard. Thus, Dolce gets their paths first.
    func copyFiles() {
        guard phase == .connected else { return }
        isWaitingForPaths = true
        press(Keysym.c, with: [.option, .command])
        let current = generation
        Task { [weak self, timing] in
            await timing.sleep(Self.clipboardAnswerTimeout)
            guard let self, current == generation, isWaitingForPaths else { return }
            failToCopyFiles()
        }
    }

    private func failToCopyFiles() {
        isWaitingForPaths = false
        files.failure = String(localized: "Open the Finder on the Mac, select the files, and try again.")
    }

    private func receive(_ clipboard: Clipboard) {
        if let sentClipboard, clipboard.isEcho(of: sentClipboard) {
            onClipboardStored?()
            onClipboardStored = nil
            if pasteboard.changeCount == sharedClipboardVersion { return }
        }
        sentClipboard = nil
        if isWaitingForPaths, let client, !clipboard.paths.isEmpty {
            isWaitingForPaths = false
            fetch(clipboard.paths, through: client)
            return
        }
        if isWaitingForPaths { failToCopyFiles() }
        clipboard.write(to: pasteboard)
        sharedClipboardVersion = pasteboard.changeCount
    }

    private func fetch(_ paths: [String], through client: any RemoteClient) {
        files.fetch(paths, through: client, to: pasteboard) { [weak self] in
            guard let self else { return }
            sharedClipboardVersion = pasteboard.changeCount
            // The Mac clipboard contains the paths as text. This makes them files again.
            let clipboard = Clipboard(macFiles: paths)
            sentClipboard = clipboard
            client.send(AppleMessage.clipboard(clipboard))
        }
    }

    private func pasteFiles(_ providers: [NSItemProvider], with modifiers: [ModifierKey]) {
        guard let client else { return }
        sharedClipboardVersion = pasteboard.changeCount
        let current = generation
        files.store(providers, through: client) { [weak self] paths in
            guard let self, current == generation else { return }
            let clipboard = Clipboard(macFiles: paths)
            sentClipboard = clipboard
            onClipboardStored = { [weak self] in self?.pressPaste(with: modifiers, after: Self.filePasteDelay) }
            client.send(AppleMessage.clipboard(clipboard))
            client.send(AppleMessage.fetchPasteboard)
            Task { [weak self, timing] in
                await timing.sleep(Self.clipboardAnswerTimeout)
                guard let self, current == generation, let onClipboardStored else { return }
                self.onClipboardStored = nil
                onClipboardStored()
            }
        } onFailure: { [weak self] in
            self?.sharedClipboardVersion = nil
        }
    }

    private func pressPaste(with modifiers: [ModifierKey], after delay: Duration) {
        let current = generation
        Task { [weak self, timing] in
            await timing.sleep(delay)
            guard let self, current == generation else { return }
            press(Keysym.v, with: modifiers)
        }
    }

    /// Pastes on the Mac. If this device has a newer clipboard, the Mac gets it first.
    /// The result is false if Dolce cannot read that clipboard. Then the Mac pastes its own content.
    @discardableResult
    func paste(with modifiers: [ModifierKey] = [.command]) -> Bool {
        guard phase == .connected, pasteboard.hasContentForMac, pasteboard.changeCount != sharedClipboardVersion else {
            press(Keysym.v, with: modifiers)
            return true
        }
        let providers = pasteboard.files
        if !providers.isEmpty {
            pasteFiles(providers, with: modifiers)
            return true
        }
        guard let clipboard = Clipboard(pasteboard), clipboard.size < PasteboardArchive.maximumSize else {
            press(Keysym.v, with: modifiers)
            return false
        }
        sharedClipboardVersion = pasteboard.changeCount
        let current = generation
        Task { [weak self] in
            let message = await Self.message(for: clipboard)
            guard let self, current == generation else { return }
            sentClipboard = clipboard
            client?.send(message)
            pressPaste(with: modifiers, after: Self.pasteDelay)
        }
        return true
    }

    @concurrent
    private static func message(for clipboard: Clipboard) async -> Data { AppleMessage.clipboard(clipboard) }
}
