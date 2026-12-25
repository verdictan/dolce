import GameController
import UIKit

final class RemoteDisplayView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private static let idleFramesBeforePause = 30
    private static let keyRepeatDelay: Duration = .milliseconds(400)
    private static let keyRepeatInterval: Duration = .milliseconds(35)
    private static let pinchThreshold: CGFloat = 0.1
    private static let tapDistance: CGFloat = 10
    private static let practiceDistance: CGFloat = 40
    /// The Mac needs a moment to send the pointer shape for the new place.
    private static let pointerShapeDelay: Duration = .milliseconds(300)
    private static let detailDelay: Duration = .milliseconds(250)

    let session: RemoteSession
    private let renderer = DesktopRenderer()
    private var viewport = Viewport()
    private var displayLink: CADisplayLink?
    private var needsRender = true
    private var idleFrames = 0
    private var pressedKeys: [UIKeyboardHIDUsage: UInt32] = [:]
    private var keyRepeat: (code: UIKeyboardHIDUsage, task: Task<Void, Never>)?
    private var isPinching = false
    private var isScrolling = false
    private var isMovingViewport = false
    private var viewportVelocity = CGPoint.zero
    private var pinchLocation = CGPoint.zero
    private var scrollMomentum: Momentum?
    private var viewportMotion: ViewportMotion?
    private var areaMotion: (start: CGRect, end: CGRect, progress: Spring)?
    private var isLaidOutForKeyboard = false
    private var hasOpenedKeyboard = false
    private var didOpenKeyboardAutomatically = false
    private var detail: (scale: CGFloat, request: Task<Void, Never>)?
    private let slide = UIPanGestureRecognizer()
    private var hold: (start: CGPoint, isDragging: Bool)?
    private var textCheck: Task<Void, Never>?
    private var scrollAxis: ScrollAxis?
    private var practiceTravel: CGFloat = 0
    private var isDirectTouch = true
    private var pencil: UITouch?
    private var pencilStart = CGPoint.zero

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    init(session: RemoteSession) {
        self.session = session
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isOpaque = true
        backgroundColor = .black
        metalLayer.device = Graphics.shared.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        installGestures()
        addInteraction(UIPointerInteraction(delegate: self))
        addInteraction(UIPencilInteraction(delegate: self))
        addInteraction(UIDropInteraction(delegate: self))
        session.display = self
        for name in [Notification.Name.GCKeyboardDidConnect, .GCKeyboardDidDisconnect] {
            NotificationCenter.default.addObserver(self, selector: #selector(hardwareKeyboardChanged), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowLostKeys), name: UIWindow.didResignKeyNotification, object: nil
        )
        renderer.onPresented = { [weak session] arrival, appearance in
            Task { @MainActor in session?.measurements.pictureShown(arrival: arrival, appearance: appearance) }
        }
        if let shape = session.cursorShape { renderer.setCursor(shape) }
        desktopChanged()
        registerForTraitChanges([UITraitDisplayScale.self]) { (view: RemoteDisplayView, _) in view.setNeedsLayout() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Storyboards are not used") }

    // MARK: Rendering

    override func didMoveToWindow() {
        super.didMoveToWindow()
        displayLink?.invalidate()
        displayLink = nil
        ExternalDisplay.shared.remove(self)
        guard window != nil else { return stopKeyRepeat() }
        ExternalDisplay.shared.add(self)
        let link = CADisplayLink(target: self, selector: #selector(renderIfNeeded))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
        setNeedsLayout()
        becomeFirstResponder()
        openKeyboardAtStart()
        Task { [session] in session.start() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = traitCollection.displayScale
        contentScaleFactor = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width > 0, size.height > 0 else { return }
        metalLayer.drawableSize = size
        viewport.isTopAligned = bounds.height > bounds.width
        let insets = windowInsets
        if session.layoutInsets != insets { session.layoutInsets = insets }
        let area = pixels(SessionLayout.pictureArea(in: bounds.size, insets: insets, isKeyboardVisible: session.isKeyboardVisible))
        session.fillDisplay(externalScreen?.pixels ?? area.size)
        setArea(area)
        setNeedsRender()
    }

    /// The picture moves only for the keyboard. During a rotation, iOS moves the full view.
    private func setArea(_ area: CGRect) {
        let isForKeyboard = isLaidOutForKeyboard != session.isKeyboardVisible
        isLaidOutForKeyboard = session.isKeyboardVisible
        if !isForKeyboard, let areaMotion, areaMotion.end == area { return }
        areaMotion = nil
        guard area != viewport.area else { return }
        if isForKeyboard, !UIAccessibility.isReduceMotionEnabled {
            areaMotion = (viewport.area, area, Spring(value: 1))
        } else {
            showArea(area)
        }
    }

    private func showArea(_ area: CGRect) {
        viewportMotion = nil
        viewport.area = area
        if session.isKeyboardVisible { viewport.reveal(session.pointer) }
    }

    /// SwiftUI can remove the safe area of a hosted view. Thus, use the safe area of the window.
    private var windowInsets: UIEdgeInsets {
        guard let window else { return .zero }
        let frame = convert(bounds, to: window)
        let safe = window.bounds.inset(by: window.safeAreaInsets)
        let insets = UIEdgeInsets(
            top: max(0, safe.minY - frame.minY), left: max(0, safe.minX - frame.minX),
            bottom: max(0, frame.maxY - safe.maxY), right: max(0, frame.maxX - safe.maxX)
        )
        guard let orientation = window.windowScene?.effectiveGeometry.interfaceOrientation else { return insets }
        return SessionLayout.housingInsets(insets, in: orientation)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    func setNeedsRender() {
        needsRender = true
        idleFrames = 0
        displayLink?.isPaused = false
        externalScreen?.setNeedsRender()
    }

    private var externalScreen: ExternalDisplayView? { ExternalDisplay.shared.view(for: self) }

    /// The answer to a key must not wait for the start of the display link.
    func expectPicture() {
        idleFrames = 0
        displayLink?.isPaused = false
    }

    func desktopChanged() {
        guard let desktop = session.desktop else { return }
        let size = CGSize(width: desktop.width, height: desktop.height)
        if viewport.desktop != size {
            viewport.desktop = size
            viewport.reset()
        }
        detail?.request.cancel()
        detail = nil
        externalScreen?.desktopChanged()
        setNeedsRender()
    }

    func cursorChanged() {
        if let shape = session.cursorShape { renderer.setCursor(shape) }
        externalScreen?.cursorChanged()
        setNeedsRender()
    }

    func pointerMoved() {
        if !isDirectTouch { viewport.reveal(session.pointer) }
        setNeedsRender()
    }

    func picture(of desktop: any Desktop, maximumWidth: Int) async -> CGImage? {
        await renderer.picture(of: desktop, maximumWidth: maximumWidth)
    }

    /// After a zoom, the Mac sends the picture with the correct detail.
    private func updateDetail() {
        let scale = max(viewport.scale, externalScreen?.scale ?? 0)
        guard detail?.scale != scale else { return }
        detail?.request.cancel()
        detail = (scale, Task { [session] in
            try? await Task.sleep(for: Self.detailDelay)
            if !Task.isCancelled { session.showPicture(atScale: scale) }
        })
    }

    // MARK: Motion

    /// Stops the glide immediately. A picture beyond its limits continues to return.
    private func stopMotion() {
        scrollMomentum = nil
        guard viewportMotion != nil else { return }
        viewportMotion = ViewportMotion(of: viewport, velocity: .zero, anchor: pinchLocation)
    }

    private func continueMotion() {
        let time = displayLink.map { min(max($0.targetTimestamp - $0.timestamp, 1 / 240), 1 / 30) } ?? 1 / 60
        if var momentum = scrollMomentum {
            session.scroll(by: momentum.step(time), phase: .none)
            scrollMomentum = momentum.isStill ? nil : momentum
            setNeedsRender()
        }
        if var motion = viewportMotion {
            viewportMotion = motion.step(time, &viewport) ? motion : nil
            setNeedsRender()
        }
        if var motion = areaMotion {
            motion.progress.step(time)
            let isStill = motion.progress.isStill(within: 0.002)
            showArea(isStill ? motion.end : motion.end.interpolated(to: motion.start, by: motion.progress.value))
            areaMotion = isStill ? nil : motion
            setNeedsRender()
        }
    }

    /// Lets the picture glide, and returns it from beyond its limits.
    private func releaseViewport() {
        guard !isPinching, !isMovingViewport else { return }
        viewportMotion = ViewportMotion(of: viewport, velocity: pixels(viewportVelocity), anchor: pinchLocation)
        viewportVelocity = .zero
        setNeedsRender()
    }

    @objc private func renderIfNeeded() {
        continueMotion()
        if !needsRender || !render() {
            idleFrames += 1
            if idleFrames > Self.idleFramesBeforePause { displayLink?.isPaused = true }
        }
    }

    /// The result is false if there is no picture or no area for it.
    private func render() -> Bool {
        guard let desktop = session.desktop, bounds.width > 0 else { return false }
        updateDetail()
        needsRender = !renderer.draw(desktop, viewport: viewport, pointer: session.pointer, on: metalLayer)
        return true
    }

    // MARK: Touch

    /// The bar below the picture is only for the controls.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) && pixels(point).y < (areaMotion?.end ?? viewport.area).maxY
    }

    private func installGestures() {
        let fingers = [UITouch.TouchType.direct, .pencil].map { NSNumber(value: $0.rawValue) }

        func add(_ recognizer: UIGestureRecognizer) {
            recognizer.allowedTouchTypes = fingers
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }

        slide.addTarget(self, action: #selector(handleSlide))
        slide.maximumNumberOfTouches = 1
        add(slide)

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold))
        hold.minimumPressDuration = 0.5
        add(hold)

        add(UITapGestureRecognizer(target: self, action: #selector(handleTap)))

        let secondaryTap = UITapGestureRecognizer(target: self, action: #selector(handleSecondaryTap))
        secondaryTap.numberOfTouchesRequired = 2
        add(secondaryTap)

        let scroll = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        add(scroll)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleThreeFingerPan))
        pan.minimumNumberOfTouches = 3
        pan.maximumNumberOfTouches = 3
        add(pan)

        add(UIPinchGestureRecognizer(target: self, action: #selector(handlePinch)))

        for (mask, action) in [
            (UIScrollTypeMask.discrete, #selector(handleWheel)), (.continuous, #selector(handleTrackpadScroll)),
        ] {
            let recognizer = UIPanGestureRecognizer(target: self, action: action)
            recognizer.allowedScrollTypesMask = mask
            recognizer.allowedTouchTypes = []
            addGestureRecognizer(recognizer)
        }

        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleHover)))
    }

    private func pixels(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * contentScaleFactor, y: point.y * contentScaleFactor)
    }

    private func pixels(_ rectangle: CGRect) -> CGRect {
        rectangle.applying(CGAffineTransform(scaleX: contentScaleFactor, y: contentScaleFactor)).integral
    }

    private func isDirect(at point: CGPoint) -> Bool { viewport.visibleFrame.contains(pixels(point)) }

    private func movePointer(toViewPoint point: CGPoint) {
        session.movePointer(to: viewport.desktopPoint(pixels(point)))
    }

    private func movePointer(byViewDelta delta: CGPoint, speed: CGFloat) {
        let gain = 1 + min(speed / 900, 1.5)
        let distance = pixels(delta)
        session.movePointer(to: CGPoint(
            x: session.pointer.x + distance.x * gain / viewport.scale,
            y: session.pointer.y + distance.y * gain / viewport.scale
        ))
    }

    private func takeDelta(_ recognizer: UIPanGestureRecognizer) -> CGPoint {
        let delta = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        return delta
    }

    /// The pointer goes to the finger and follows it.
    @objc private func handleSlide(_ recognizer: UIPanGestureRecognizer) {
        if session.isViewOnly { return moveViewport(recognizer) }
        let delta = takeDelta(recognizer)
        guard recognizer.state == .began || recognizer.state == .changed else { return }
        movePointer(toFinger: recognizer.location(in: self))
        practice(.movePointer, by: delta)
    }

    private func movePointer(toFinger point: CGPoint) {
        isDirectTouch = true
        movePointer(toViewPoint: point)
    }

    private func cancelSlide() {
        slide.isEnabled = false
        slide.isEnabled = true
    }

    /// A slide after the hold drags. A release without a slide is a right-click.
    @objc private func handleHold(_ recognizer: UILongPressGestureRecognizer) {
        guard !session.isViewOnly else { return }
        let location = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            hold = (location, false)
            movePointer(toFinger: location)
            UIImpactFeedbackGenerator(style: .light, view: self).impactOccurred()
        case .changed:
            guard let hold else { return }
            if !hold.isDragging {
                guard hypot(location.x - hold.start.x, location.y - hold.start.y) > Self.tapDistance else { return }
                self.hold?.isDragging = true
                session.setButtons(.left)
            }
            movePointer(toFinger: location)
        case .ended, .cancelled, .failed:
            guard let hold else { return }
            self.hold = nil
            if hold.isDragging {
                if pencil == nil { session.setButtons([]) }
            } else if recognizer.state == .ended {
                session.click(.right)
            }
        default:
            break
        }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        movePointer(toFinger: recognizer.location(in: self))
        session.click(.left)
        openKeyboardForText()
    }

    @objc private func handleSecondaryTap(_ recognizer: UITapGestureRecognizer) {
        movePointer(toFinger: recognizer.location(in: self))
        session.click(.right)
    }

    @objc private func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .began {
            cancelSlide()
            isScrolling = !isPinching && !session.isViewOnly
            if isScrolling { movePointer(toFinger: recognizer.location(in: self)) }
        }
        if isScrolling { scroll(recognizer) } else { moveViewport(recognizer) }
        if recognizer.state != .began, recognizer.state != .changed { isScrolling = false }
    }

    @objc private func handleThreeFingerPan(_ recognizer: UIPanGestureRecognizer) { moveViewport(recognizer) }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .began || recognizer.state == .changed else {
            guard isPinching else { return }
            isPinching = false
            return releaseViewport()
        }
        if !isPinching {
            guard abs(recognizer.scale - 1) > Self.pinchThreshold else { return }
            isPinching = true
            cancelSlide()
            if isScrolling { session.scroll(by: .zero, phase: .ended) }
            isScrolling = false
            recognizer.scale = 1
        }
        viewportMotion = nil
        pinchLocation = pixels(recognizer.location(in: self))
        viewport.pinch(by: recognizer.scale, around: pinchLocation)
        recognizer.scale = 1
        setNeedsRender()
    }

    @objc private func handleWheel(_ recognizer: UIPanGestureRecognizer) {
        session.scroll(by: takeDelta(recognizer), phase: ScrollPhase(recognizer.state))
    }

    @objc private func handleTrackpadScroll(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .began { stopMotion() }
        scroll(recognizer)
    }

    private func scroll(_ recognizer: UIPanGestureRecognizer) {
        let delta = takeDelta(recognizer)
        if recognizer.state == .began { scrollAxis = ScrollAxis(of: delta) }
        let velocity = recognizer.velocity(in: self)
        trackpadScrolled(by: scrollAxis?.part(of: delta) ?? delta, phase: ScrollPhase(recognizer.state))
        guard recognizer.state == .ended else { return }
        scrollMomentum = Momentum(velocity: scrollAxis?.part(of: velocity) ?? velocity)
        setNeedsRender()
    }

    // MARK: Keyboard as a trackpad

    func trackpadMoved(by delta: CGPoint, speed: CGFloat) {
        isDirectTouch = false
        movePointer(byViewDelta: delta, speed: speed)
        practice(.slideOverKeys, by: delta)
    }

    func trackpadScrolled(by delta: CGPoint, phase: ScrollPhase) {
        if phase == .began { stopMotion() }
        session.scroll(by: delta, phase: phase)
    }

    private func practice(_ lesson: GestureLesson, by delta: CGPoint) {
        guard session.gestureLesson == lesson else { return }
        practiceTravel += hypot(delta.x, delta.y)
        guard practiceTravel > Self.practiceDistance else { return }
        practiceTravel = 0
        session.practiced(lesson)
    }

    func trackpadScrollEnded(velocity: CGPoint) {
        session.scroll(by: .zero, phase: .ended)
        scrollMomentum = Momentum(velocity: velocity)
        setNeedsRender()
    }

    private func moveViewport(_ recognizer: UIPanGestureRecognizer) {
        viewportMotion = nil
        viewport.drag(by: pixels(takeDelta(recognizer)))
        setNeedsRender()
        isMovingViewport = recognizer.state == .began || recognizer.state == .changed
        guard !isMovingViewport else { return }
        viewportVelocity = recognizer.state == .ended ? recognizer.velocity(in: self) : .zero
        releaseViewport()
    }

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        guard recognizer.state == .began || recognizer.state == .changed else { return }
        let location = recognizer.location(in: self)
        isDirectTouch = true
        let isPencil = recognizer.zOffset > 0
        if !isPencil || isDirect(at: location) { movePointer(toViewPoint: location) }
    }

    // MARK: Apple Pencil

    private func startsPencilStroke(_ touch: UITouch) -> Bool {
        touch.type == .pencil && isDirect(at: touch.location(in: self))
    }

    private func beginPencilStroke(_ touches: Set<UITouch>) {
        guard pencil == nil, let touch = touches.first(where: startsPencilStroke) else { return }
        pencil = touch
        pencilStart = touch.location(in: self)
        cancelFingerGestures()
        stopMotion()
        isDirectTouch = true
        movePointer(toViewPoint: touch.preciseLocation(in: self))
        session.setButtons(.left)
    }

    private func continuePencilStroke(_ touches: Set<UITouch>, _ event: UIEvent?) {
        guard let pencil, touches.contains(pencil) else { return }
        for touch in event?.coalescedTouches(for: pencil) ?? [pencil] {
            movePointer(toViewPoint: touch.preciseLocation(in: self))
        }
    }

    private func endPencilStroke(_ touches: Set<UITouch>) {
        guard let pencil, touches.contains(pencil) else { return }
        self.pencil = nil
        session.setButtons([])
        let end = pencil.location(in: self)
        if hypot(end.x - pencilStart.x, end.y - pencilStart.y) < Self.tapDistance { openKeyboardForText() }
    }

    /// The hand can touch the screen before the Pencil does.
    private func cancelFingerGestures() {
        for recognizer in gestureRecognizers ?? [] where recognizer.delegate === self {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
    }

    private func rightClick(_ pose: UIPencilHoverPose?) {
        guard pencil == nil else { return }
        if let pose, isDirect(at: pose.location) { movePointer(toViewPoint: pose.location) }
        session.click(.right)
    }

    // MARK: Mouse and trackpad

    private func followMouse(_ touches: Set<UITouch>, _ event: UIEvent?) {
        guard let touch = touches.first(where: { $0.type == .indirectPointer }) else { return }
        isDirectTouch = true
        movePointer(toViewPoint: touch.location(in: self))
        guard touch.phase != .ended, touch.phase != .cancelled else { return session.setButtons([]) }
        let mask = event?.buttonMask ?? .primary
        var buttons: PointerButtons = []
        if mask.contains(.primary) { buttons.insert(.left) }
        if mask.contains(.secondary) { buttons.insert(.right) }
        if mask.contains(.button(3)) { buttons.insert(.middle) }
        session.setButtons(buttons)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopMotion()
        if !isFirstResponder { becomeFirstResponder() }
        if session.showsControls { session.showsControls = false }
        followMouse(touches, event)
        beginPencilStroke(touches)
        followFirstFinger(touches, event)
    }

    /// The pointer must not wait until the touch becomes a slide.
    private func followFirstFinger(_ touches: Set<UITouch>, _ event: UIEvent?) {
        guard pencil == nil, let touch = touches.first, touch.type == .direct, event?.allTouches?.count == 1,
              isDirect(at: touch.location(in: self)) else { return }
        movePointer(toFinger: touch.location(in: self))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        followMouse(touches, event)
        continuePencilStroke(touches, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        followMouse(touches, event)
        continuePencilStroke(touches, event)
        endPencilStroke(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        followMouse(touches, event)
        endPencilStroke(touches)
    }

    // MARK: Hardware keyboard

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        scrollMomentum = nil
        var unhandled = presses
        for press in presses {
            guard let key = press.key, let keysym = keysym(for: key) else { continue }
            unhandled.remove(press)
            pressedKeys[key.keyCode] = keysym
            if key.modifierFlags.contains(.command), key.charactersIgnoringModifiers.lowercased() == "v" {
                session.paste(with: ModifierKey.held(in: key.modifierFlags))
                continue
            }
            session.setKey(keysym, isDown: true)
            if ModifierKey(key.keyCode) == nil { startKeyRepeat(key.keyCode, keysym) }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = releaseKeys(presses)
        if !unhandled.isEmpty { super.pressesEnded(unhandled, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = releaseKeys(presses)
        if !unhandled.isEmpty { super.pressesCancelled(unhandled, with: event) }
    }

    private func releaseKeys(_ presses: Set<UIPress>) -> Set<UIPress> {
        presses.filter { press in
            guard let code = press.key?.keyCode, let keysym = pressedKeys.removeValue(forKey: code) else { return true }
            if keyRepeat?.code == code { stopKeyRepeat() }
            session.setKey(keysym, isDown: false)
            if ModifierKey(code) == nil { session.releaseStickyModifiers() }
            return false
        }
    }

    private func keysym(for key: UIKey) -> UInt32? {
        if let modifier = ModifierKey(key.keyCode) { return modifier.keysym }
        if let special = Keysym.special(key.keyCode) { return special }
        let isShortcut = !key.modifierFlags.isDisjoint(with: [.command, .control])
        let text = isShortcut || key.characters.isEmpty ? key.charactersIgnoringModifiers : key.characters
        return text.unicodeScalars.first.map(session.applyStickyOption).flatMap(Keysym.character)
    }

    private func startKeyRepeat(_ code: UIKeyboardHIDUsage, _ keysym: UInt32) {
        stopKeyRepeat()
        let task = Task { [weak self, timing = session.timing] in
            await timing.sleep(Self.keyRepeatDelay)
            while !Task.isCancelled {
                self?.session.setKey(keysym, isDown: true)
                await timing.sleep(Self.keyRepeatInterval)
            }
        }
        keyRepeat = (code, task)
    }

    private func stopKeyRepeat() {
        keyRepeat?.task.cancel()
        keyRepeat = nil
    }

    /// The key releases go to the other window. Thus, the Mac would keep these keys down.
    @objc private func windowLostKeys(_ notification: Notification) {
        guard notification.object as? UIWindow === window else { return }
        stopKeyRepeat()
        pressedKeys.values.forEach { session.setKey($0, isDown: false) }
        pressedKeys = [:]
    }

    func releaseHardwareKeys() {
        stopKeyRepeat()
        pressedKeys = [:]
        session.releaseAllKeys()
    }

    // MARK: Dolce keyboard

    override var canBecomeFirstResponder: Bool { true }

    private func openKeyboardAtStart() {
        guard !hasOpenedKeyboard, !session.mac.isDemo else { return }
        hasOpenedKeyboard = true
        openKeyboardWithoutHardwareKeyboard()
    }

    /// A hardware keyboard has its own keys.
    private func openKeyboardWithoutHardwareKeyboard() {
        guard !session.isKeyboardVisible, !session.isViewOnly, !session.hasHardwareKeyboard(),
              session.gestureLesson?.comesBeforeKeyboard != true
        else { return }
        session.isKeyboardVisible = true
        didOpenKeyboardAutomatically = true
    }

    /// A tap on text probably starts text input.
    private func openKeyboardForText() {
        textCheck?.cancel()
        textCheck = Task { [weak self, timing = session.timing] in
            await timing.sleep(Self.pointerShapeDelay)
            guard let self, !Task.isCancelled, session.cursorShape?.isTextPointer == true else { return }
            openKeyboardWithoutHardwareKeyboard()
        }
    }

    @objc private func hardwareKeyboardChanged() {
        if !session.hasHardwareKeyboard() {
            openKeyboardWithoutHardwareKeyboard()
        } else if didOpenKeyboardAutomatically {
            session.isKeyboardVisible = false
        }
    }

    func keyboardVisibilityChanged() {
        if !session.isKeyboardVisible { didOpenKeyboardAutomatically = false }
        if !isFirstResponder { becomeFirstResponder() }
        setNeedsLayout()
    }

    override func resignFirstResponder() -> Bool {
        let didResign = super.resignFirstResponder()
        if didResign { releaseHardwareKeys() }
        return didResign
    }
}

private extension CGRect {
    func interpolated(to other: CGRect, by amount: CGFloat) -> CGRect {
        func mix(_ start: CGFloat, _ end: CGFloat) -> CGFloat { start + (end - start) * amount }
        return CGRect(
            x: mix(minX, other.minX), y: mix(minY, other.minY), width: mix(width, other.width), height: mix(height, other.height)
        ).integral
    }
}

extension RemoteDisplayView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        pencil == nil && !startsPencilStroke(touch) && isDirect(at: touch.location(in: self))
    }

    func gestureRecognizer(
        _ first: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith second: UIGestureRecognizer
    ) -> Bool {
        func isTwoFingerPan(_ recognizer: UIGestureRecognizer) -> Bool {
            (recognizer as? UIPanGestureRecognizer)?.minimumNumberOfTouches == 2
        }
        func isTwoFingerGesture(_ recognizer: UIGestureRecognizer) -> Bool {
            recognizer is UIPinchGestureRecognizer || isTwoFingerPan(recognizer)
        }
        // A second finger can change a slide into a scroll or a zoom.
        return isTwoFingerGesture(first) && isTwoFingerGesture(second)
            || first === slide && isTwoFingerGesture(second) || second === slide && isTwoFingerGesture(first)
    }
}

extension RemoteDisplayView: UIPencilInteractionDelegate {
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        guard session.rightClicksWithPencilTap, UIPencilInteraction.preferredTapAction != .ignore else { return }
        rightClick(tap.hoverPose)
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        let action = UIPencilInteraction.preferredSqueezeAction
        guard squeeze.phase == .ended, action != .ignore, action != .runSystemShortcut else { return }
        rightClick(squeeze.hoverPose)
    }
}

extension RemoteDisplayView: UIDropInteractionDelegate {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle drop: any UIDropSession) -> Bool {
        session.acceptsDrop && drop.items.contains { $0.itemProvider.isDroppable }
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate drop: any UIDropSession) -> UIDropProposal {
        let isOnPicture = session.acceptsDrop && isDirect(at: drop.location(in: self))
        return UIDropProposal(operation: isOnPicture ? .copy : .cancel)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop drop: any UIDropSession) {
        isDirectTouch = true
        session.drop(
            drop.items.map(\.itemProvider).filter(\.isDroppable),
            at: viewport.desktopPoint(pixels(drop.location(in: self)))
        )
    }
}

extension RemoteDisplayView: UIPointerInteractionDelegate {
    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        .hidden()
    }
}

private extension ScrollPhase {
    init(_ state: UIGestureRecognizer.State) {
        self = switch state {
        case .began: .began
        case .changed: .changed
        default: .ended
        }
    }
}
