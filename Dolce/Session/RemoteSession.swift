import GameController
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
    private static let displayAnswerTimeout: Duration = .seconds(4)
    private static let displayChangeDelay: Duration = .milliseconds(400)
    private static let lessonSuccessTime: Duration = .milliseconds(900)
    private static let localPointerPriority: Duration = .milliseconds(500)
    private static let log = Logger(subsystem: "dolce", category: "session")

    let mac: SavedMac
    let files: FileExchange
    let measurements = SessionMeasurements()
    let shortcuts: MacShortcutList
    let savedTexts: SavedTextList
    let dictation: Dictation
    let pictureInPicture = PictureInPicture()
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
    enum DisplaySearch: Equatable {
        case searching
        case found([MacDisplay])
        case unavailable
    }

    private(set) var displaySearch: DisplaySearch?
    private(set) var shownDisplay: MacDisplay.ID?
    /// A virtual display contains all windows of the Mac.
    var canChooseDisplay: Bool { phase == .connected && !usesHighPerformance && !hasVirtualDisplay && !mac.isDemo }
    private(set) var stickyModifiers: Set<ModifierKey> = []
    var isKeyboardVisible = false {
        didSet {
            display?.keyboardVisibilityChanged()
            guard isKeyboardVisible != oldValue, let lesson = gestureLesson else { return }
            if isKeyboardVisible, lesson == .openKeyboard {
                show(.type)
            } else if !isKeyboardVisible, practicesKeyboard, lesson == .type || lesson == .slideOverKeys {
                show(.openKeyboard)
            }
        }
    }
    var showsControls = false
    private(set) var isViewOnly = false
    var rightClicksWithPencilTap: Bool {
        didSet { defaults.set(rightClicksWithPencilTap, forKey: "rightClicksWithPencilTap") }
    }
    var letterLayout: LetterLayout { didSet { letterLayout.save(in: defaults) } }
    /// The camera housing is only on one side of an iPhone in landscape.
    var layoutInsets = UIEdgeInsets.zero
    private(set) var gestureLesson: GestureLesson? { didSet { display?.setNeedsRender() } }
    /// The card shows the success for a moment.
    private(set) var isLessonDone = false
    /// A person with a hardware keyboard does not need the Dolce keyboard.
    private var practicesKeyboard = true
    var lessonCount: Int { practicesKeyboard ? 6 : 5 }
    var lastPicture: UIImage? { pictures[mac.id] }
    var isStandardFallback: Bool { mac.usesHighPerformance && !usesHighPerformance }

    @ObservationIgnored weak var display: RemoteDisplayView?
    @ObservationIgnored private(set) var desktop: (any Desktop)?
    @ObservationIgnored private(set) var cursorShape: CursorShape?
    @ObservationIgnored private(set) var pointer = CGPoint.zero
    @ObservationIgnored private(set) var buttons: PointerButtons = []
    @ObservationIgnored let pasteboard: UIPasteboard
    @ObservationIgnored let timing: Timing
    @ObservationIgnored let hasHardwareKeyboard: () -> Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let makeClient: (ClientRequest) -> any RemoteClient
    @ObservationIgnored private let password: String
    @ObservationIgnored private let pictures: MacPictures
    @ObservationIgnored private let inbox: SharedInbox?
    @ObservationIgnored private var hasShownLessons = false
    /// The Mac already has this version of the clipboard. Thus, a paste does not ask the person again.
    @ObservationIgnored private var sharedClipboardVersion: Int? {
        didSet { defaults.set(sharedClipboardVersion, forKey: sharedClipboardKey) }
    }
    private var sharedClipboardKey: String { "sharedClipboardVersion.\(mac.id)" }
    /// The Mac sends each new clipboard back.
    @ObservationIgnored private var sentClipboard: Clipboard?
    @ObservationIgnored private var onClipboardStored: (() -> Void)?
    @ObservationIgnored private var isWaitingForPaths = false
    @ObservationIgnored private var client: (any RemoteClient)?
    @ObservationIgnored private var events: Task<Void, Never>?
    @ObservationIgnored private var filledPixels: CGSize?
    /// In Standard mode, the Mac shows its physical screen until the first display request.
    private var hasVirtualDisplay = false
    @ObservationIgnored private var displayChange: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var firstPicture: ContinuousClock.Instant?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var heldKeys: Set<UInt32> = []
    @ObservationIgnored private var scrollRemainder = CGPoint.zero
    @ObservationIgnored private var lastLocalMove: ContinuousClock.Instant
    @ObservationIgnored private let backgroundTime = BackgroundTime()

    init(
        mac: SavedMac, password: String, pictures: MacPictures, defaults: UserDefaults = .standard,
        pasteboard: UIPasteboard = .general, timing: Timing = .system,
        makeClient: @escaping (ClientRequest) -> any RemoteClient = { $0.makeClient() },
        hasHardwareKeyboard: @escaping () -> Bool = { GCKeyboard.coalesced != nil },
        inbox: SharedInbox? = .shared, makeListener: @escaping () -> any SpeechListener = { MicrophoneListener() }
    ) {
        self.inbox = inbox
        dictation = Dictation(makeListener: makeListener)
        savedTexts = SavedTextList(defaults: defaults)
        self.defaults = defaults
        self.pasteboard = pasteboard
        self.timing = timing
        self.hasHardwareKeyboard = hasHardwareKeyboard
        self.makeClient = makeClient
        lastLocalMove = timing.now()
        files = FileExchange(timing: timing)
        self.mac = mac
        self.password = password
        self.pictures = pictures
        lifecycle = ConnectionLifecycle(
            usesHighPerformance: mac.usesHighPerformance, isKnownMac: defaults.bool(forKey: Self.knownMacKey(mac))
        )
        shortcuts = MacShortcutList(defaults: defaults)
        rightClicksWithPencilTap = defaults.bool(forKey: "rightClicksWithPencilTap")
        letterLayout = .saved(in: defaults)
        sharedClipboardVersion = defaults.object(forKey: sharedClipboardKey) as? Int
        pictureInPicture.desktop = { [weak self] in self?.desktop }
        pictureInPicture.onStop = { [weak self] in self?.smallPictureClosed() }
    }

    private static func knownMacKey(_ mac: SavedMac) -> String { "wasConnected.\(mac.id)" }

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
        let visibleArea = SessionLayout.pictureArea(
            in: window.bounds.size,
            insets: SessionLayout.housingInsets(window.safeAreaInsets, in: window.windowScene?.effectiveGeometry.interfaceOrientation ?? .unknown),
            isKeyboardVisible: isKeyboardVisible
        )
        let displayScale = window.traitCollection.displayScale
        let externalScreen = display.flatMap { ExternalDisplay.shared.view(for: $0) }
        let visiblePixels = externalScreen?.pixels
            ?? CGSize(width: visibleArea.width * displayScale, height: visibleArea.height * displayScale)
        let framesPerSecond = max(screen.maximumFramesPerSecond, externalScreen?.window?.windowScene?.screen.maximumFramesPerSecond ?? 0)
        let client = makeClient(ClientRequest(
            endpoint: mac.address.endpoint, credentials: credentials, usesHighPerformance: usesHighPerformance,
            display: VirtualDisplay(filling: visiblePixels),
            visiblePixels: visiblePixels,
            refreshRate: max(60, framesPerSecond), onEvent: onEvent
        ))
        self.client = client
        events = Task { [weak self] in
            for await event in stream { self?.handle(event, generation: current) }
        }
        client.start()
    }

    /// A long session without a failure shows that Dolce works well for this person.
    func finish() {
        if phase == .connected, !mac.isDemo, let firstPicture, timing.now() - firstPicture >= RatingRequest.minimumDuration {
            RatingRequest(defaults: defaults).countSession()
        }
        pictureInPicture.stop()
        disconnect()
    }

    func disconnect() {
        generation += 1
        if lifecycle.isWaitingForPicture { lifecycle.close() }
        files.interrupt()
        dictation.cancel()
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
        dictation.cancel()
        releaseAllKeys()
        setButtons([])
        if !pictureInPicture.isActive { limitBackgroundTime() }
    }

    /// iOS lets the app run while the small window is open.
    private func smallPictureClosed() {
        if lifecycle.isSuspended { limitBackgroundTime() }
    }

    private func limitBackgroundTime() {
        backgroundTime.begin { [weak self] in self?.disconnect() }
    }

    func resume() {
        guard lifecycle.resume() else { return }
        Self.log.info("The app is active again")
        backgroundTime.end()
        pictureInPicture.stop()
        display?.setNeedsRender()
        guard client != nil else { return reconnect() }
        guard phase == .connected else { return }
        checkConnection()
        sendSharedContent()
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

    func findDisplays() {
        displaySearch = .searching
        client?.requestDisplays()
        let current = generation
        Task { [weak self, timing] in
            await timing.sleep(Self.displayAnswerTimeout)
            guard let self, current == generation, displaySearch == .searching else { return }
            displaySearch = .unavailable
        }
    }

    func showDisplay(_ id: MacDisplay.ID?) {
        guard id != shownDisplay else { return }
        shownDisplay = id
        client?.selectDisplay(id)
    }

    /// The person can watch the Mac without an accidental click or key.
    func setViewOnly(_ isOn: Bool) {
        if isOn {
            releaseAllKeys()
            setButtons([])
            isKeyboardVisible = false
            dictation.cancel()
        }
        isViewOnly = isOn
    }

    func showPicture(atScale scale: CGFloat) { client?.setPictureScale(Double(scale)) }

    /// The Mac display takes the shape of this area.
    func fillDisplay(_ pixels: CGSize) {
        guard pixels != filledPixels else { return }
        filledPixels = pixels
        displayChange?.cancel()
        displayChange = Task { [weak self, timing] in
            await timing.sleep(Self.displayChangeDelay)
            guard let self, !Task.isCancelled else { return }
            // In Standard mode, the physical screen of the Mac stays on until the Dolce keyboard opens.
            guard usesHighPerformance || hasVirtualDisplay || isKeyboardVisible else { return }
            hasVirtualDisplay = true
            let newDisplay = VirtualDisplay(filling: pixels)
            Self.log.info("Asking for a display of \(newDisplay.width) x \(newDisplay.height) pixels")
            client?.setDisplay(newDisplay)
        }
    }

    func fullPicture() async -> CGImage? {
        guard let desktop, let display else { return nil }
        return await display.picture(of: desktop, maximumWidth: desktop.texture.width)
    }

    func savePicture() {
        guard !mac.isDemo, let desktop, let display else { return }
        Task { [pictures, id = mac.id] in
            guard let picture = await display.picture(of: desktop, maximumWidth: MacPictures.maximumWidth) else { return }
            await pictures.save(picture, for: id)
        }
    }

    /// VoiceOver uses these gestures itself.
    func desktopShown() {
        guard mac.isDemo, !hasShownLessons, !UIAccessibility.isVoiceOverRunning else { return }
        startGestureLessons()
    }

    func practiced(_ lesson: GestureLesson) {
        guard lesson == gestureLesson, !isLessonDone else { return }
        isLessonDone = true
        Task { [weak self, timing] in
            await timing.sleep(Self.lessonSuccessTime)
            guard let self, gestureLesson == lesson, isLessonDone else { return }
            showLesson(after: lesson)
        }
    }

    func skipLesson() {
        guard let gestureLesson else { return }
        if gestureLesson == .openKeyboard { isKeyboardVisible = true } else { showLesson(after: gestureLesson) }
    }

    func endGestureLessons() { show(nil) }

    func startGestureLessons() {
        hasShownLessons = true
        setViewOnly(false)
        practicesKeyboard = !hasHardwareKeyboard()
        isKeyboardVisible = false
        show(.welcome)
    }

    func beginGestures() { show(.movePointer) }

    private func showLesson(after lesson: GestureLesson) {
        switch lesson.next {
        case .openKeyboard where isKeyboardVisible || !practicesKeyboard: show(.type)
        case .slideOverKeys where !practicesKeyboard: show(.finished)
        case let next: show(next)
        }
    }

    private func show(_ lesson: GestureLesson?) {
        isLessonDone = false
        gestureLesson = lesson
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
            pointer = Self.clamp(pointer, to: newDesktop)
            lifecycle.pictureArrived()
            if firstPicture == nil { firstPicture = timing.now() }
            defaults.set(true, forKey: Self.knownMacKey(mac))
            hasVirtualDisplay = usesHighPerformance || mac.isDemo
            if !usesHighPerformance, isKeyboardVisible, let filledPixels {
                hasVirtualDisplay = true
                client?.setDisplay(VirtualDisplay(filling: filledPixels))
            } else if !usesHighPerformance, let shownDisplay {
                client?.selectDisplay(shownDisplay)
            }
            let seconds = measurements.pictureArrived(at: timing.now(), through: client?.interface) ?? 0
            Self.log.info(
                "Connected: \(newDesktop.texture.width) x \(newDesktop.texture.height) pixels, first picture after \(seconds, format: .fixed(precision: 2)) s"
            )
            display?.desktopChanged()
            sendSharedContent()
        case .desktopReplaced(let newDesktop):
            let previous = desktop
            desktop = newDesktop
            if let previous { keepPointerPlace(from: previous, to: newDesktop) }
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
        case .practiced(let lesson):
            practiced(lesson)
        case .cursorShape(let shape):
            cursorShape = shape
            display?.cursorChanged()
        case .cursorPosition(let x, let y):
            guard timing.now() - lastLocalMove > Self.localPointerPriority else { return }
            pointer = CGPoint(x: x, y: y)
            display?.pointerMoved()
        case .clipboard(let clipboard):
            receive(clipboard)
        case .displays(let displays):
            displaySearch = .found(displays)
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
                pictureInPicture.stop()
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

    /// The Mac scrolls the content below the pointer. Thus, the pointer must not end at the edge of a smaller screen.
    private func keepPointerPlace(from previous: any Desktop, to desktop: any Desktop) {
        guard previous.width != desktop.width || previous.height != desktop.height else { return }
        let place = CGPoint(
            x: pointer.x * CGFloat(desktop.width) / CGFloat(previous.width),
            y: pointer.y * CGFloat(desktop.height) / CGFloat(previous.height)
        )
        if isViewOnly { pointer = Self.clamp(place, to: desktop) } else { movePointer(to: place) }
    }

    private static func clamp(_ point: CGPoint, to desktop: any Desktop) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), CGFloat(desktop.width - 1)), y: min(max(point.y, 0), CGFloat(desktop.height - 1)))
    }

    func movePointer(to point: CGPoint) {
        guard !isViewOnly, let desktop else { return }
        let target = Self.clamp(point, to: desktop)
        lastLocalMove = timing.now()
        guard target != pointer else { return }
        pointer = target
        sendPointer(buttons)
        display?.pointerMoved()
    }

    func setButtons(_ newButtons: PointerButtons) {
        guard !isViewOnly, newButtons != buttons else { return }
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
        guard !isViewOnly else { return }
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
        guard !isViewOnly else { return }
        if isDown { heldKeys.insert(keysym) } else { heldKeys.remove(keysym) }
        if isDown, !ModifierKey.allCases.contains(where: { $0.keysym == keysym }) {
            measurements.keyPressed(at: Profiling.uptime)
            display?.expectPicture()
        }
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

    func toggleDictation() {
        guard !dictation.isOn else { return dictation.stop() }
        guard phase == .connected, !isViewOnly else { return }
        dictation.start { [weak self] in self?.typePlainly($0) }
    }

    /// A sticky key must not change the text into shortcuts.
    func typePlainly(_ text: String) {
        releaseStickyModifiers()
        type(text)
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
        guard phase == .connected, !isViewOnly else { return }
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

    /// The person selects the place on the Mac first. Thus, Dolce only fills the clipboard of the Mac.
    func sendSharedContent() {
        guard phase == .connected, !isViewOnly, !mac.isDemo, !files.isActive, files.notice != .readyToPaste, let client, let inbox,
              let content = inbox.contents().first(where: { $0.mac == mac.id }) else { return }
        let sharedFiles = inbox.files(of: content)
        let current = generation
        let send = { [weak self] (clipboard: Clipboard) in
            inbox.delete(content.id)
            guard let self, current == generation else { return }
            sentClipboard = clipboard
            sharedClipboardVersion = pasteboard.changeCount
            client.send(AppleMessage.clipboard(clipboard))
            files.offerPaste()
        }
        if sharedFiles.isEmpty {
            send(Clipboard(text: content.text ?? ""))
        } else {
            files.store(through: client) { send(Clipboard(macFiles: $0)) } files: { sharedFiles }
        }
    }

    func pasteSharedContent() {
        files.dismissNotice()
        paste()
        sendSharedContent()
    }

    var acceptsDrop: Bool { phase == .connected && !isViewOnly && !mac.isDemo }

    /// The click brings the window below the finger to the front. Thus, the files go into that window.
    func drop(_ providers: [NSItemProvider], at point: CGPoint) {
        guard acceptsDrop, !providers.isEmpty else { return }
        movePointer(to: point)
        click(.left)
        pasteFiles(providers, with: [.command])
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
        guard !isViewOnly else { return true }
        guard phase == .connected, pasteboard.hasContentForMac, pasteboard.changeCount != sharedClipboardVersion else {
            press(Keysym.v, with: modifiers)
            return true
        }
        let providers = mac.isDemo ? [] : pasteboard.files
        if !providers.isEmpty {
            sharedClipboardVersion = pasteboard.changeCount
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
