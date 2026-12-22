import SwiftUI
import UIKit

struct RemoteDisplay: UIViewRepresentable {
    let session: RemoteSession

    func makeUIView(context: Context) -> RemoteDisplayView { RemoteDisplayView(session: session) }
    func updateUIView(_ view: RemoteDisplayView, context: Context) {}
}

final class RemoteDisplayView: UIView, UIKeyInput {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private static let idleFramesBeforePause = 30
    private static let keyRepeatDelay: Duration = .milliseconds(400)
    private static let keyRepeatInterval: Duration = .milliseconds(35)
    private static let pinchThreshold: CGFloat = 0.1

    private let session: RemoteSession
    private let renderer = DesktopRenderer()
    private let hiddenKeyboard = UIView()
    private var viewport = Viewport()
    private var displayLink: CADisplayLink?
    private var needsRender = true
    private var idleFrames = 0
    private var pressedKeys: [UIKeyboardHIDUsage: UInt32] = [:]
    private var keyRepeat: (code: UIKeyboardHIDUsage, task: Task<Void, Never>)?
    private var isPinching = false
    private var lastDragLocation = CGPoint.zero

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
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        installGestures()
        addInteraction(UIPointerInteraction(delegate: self))
        session.display = self
        colorSpaceChanged()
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
        guard window != nil else { return stopKeyRepeat() }
        let link = CADisplayLink(target: self, selector: #selector(renderIfNeeded))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
        becomeFirstResponder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = traitCollection.displayScale
        contentScaleFactor = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width > 0, size.height > 0 else { return }
        metalLayer.drawableSize = size
        viewport.screen = size
        if session.isKeyboardVisible { viewport.reveal(session.pointer) }
        setNeedsRender()
    }

    func setNeedsRender() {
        needsRender = true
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
        setNeedsRender()
    }

    func cursorChanged() {
        if let shape = session.cursorShape { renderer.setCursor(shape) }
        setNeedsRender()
    }

    func pointerMoved() {
        if session.pointerMode == .trackpad { viewport.reveal(session.pointer) }
        setNeedsRender()
    }

    func colorSpaceChanged() {
        metalLayer.colorspace = CGColorSpace(name: session.usesWideColor || session.mac.usesHighPerformance ? CGColorSpace.displayP3 : CGColorSpace.sRGB)
        setNeedsRender()
    }

    func resetZoom() {
        viewport.reset()
        setNeedsRender()
    }

    @objc private func renderIfNeeded() {
        guard needsRender, let desktop = session.desktop, bounds.width > 0 else {
            idleFrames += 1
            if idleFrames > Self.idleFramesBeforePause { displayLink?.isPaused = true }
            return
        }
        needsRender = !renderer.draw(desktop, viewport: viewport, pointer: session.pointer, on: metalLayer)
    }

    // MARK: Touch

    private func installGestures() {
        let fingers = [UITouch.TouchType.direct, .pencil].map { NSNumber(value: $0.rawValue) }

        func add(_ recognizer: UIGestureRecognizer) {
            recognizer.allowedTouchTypes = fingers
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }

        let drag = UIPanGestureRecognizer(target: self, action: #selector(handleDrag))
        drag.maximumNumberOfTouches = 1
        add(drag)

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold))
        hold.minimumPressDuration = 0.3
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

        let wheel = UIPanGestureRecognizer(target: self, action: #selector(handleWheel))
        wheel.allowedScrollTypesMask = .all
        wheel.allowedTouchTypes = []
        addGestureRecognizer(wheel)

        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleHover)))
    }

    private func pixels(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * contentScaleFactor, y: point.y * contentScaleFactor)
    }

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

    @objc private func handleDrag(_ recognizer: UIPanGestureRecognizer) {
        let delta = takeDelta(recognizer)
        let location = recognizer.location(in: self)
        switch (session.pointerMode, recognizer.state) {
        case (.trackpad, .began), (.trackpad, .changed):
            let velocity = recognizer.velocity(in: self)
            movePointer(byViewDelta: delta, speed: hypot(velocity.x, velocity.y))
        case (.touch, .began):
            movePointer(toViewPoint: CGPoint(x: location.x - delta.x, y: location.y - delta.y))
            session.setButtons(.left)
            movePointer(toViewPoint: location)
        case (.touch, .changed):
            movePointer(toViewPoint: location)
        case (_, .ended), (_, .cancelled), (_, .failed):
            session.setButtons([])
        default:
            break
        }
    }

    @objc private func handleHold(_ recognizer: UILongPressGestureRecognizer) {
        let location = recognizer.location(in: self)
        switch (session.pointerMode, recognizer.state) {
        case (.trackpad, .began):
            lastDragLocation = location
            session.setButtons(.left)
            UIImpactFeedbackGenerator(style: .light, view: self).impactOccurred()
        case (.trackpad, .changed):
            let delta = CGPoint(x: location.x - lastDragLocation.x, y: location.y - lastDragLocation.y)
            lastDragLocation = location
            movePointer(byViewDelta: delta, speed: 0)
        case (.touch, .began):
            movePointer(toViewPoint: location)
            session.click(.right)
            UIImpactFeedbackGenerator(style: .light, view: self).impactOccurred()
        case (_, .ended), (_, .cancelled), (_, .failed):
            session.setButtons([])
        default:
            break
        }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        if session.pointerMode == .touch { movePointer(toViewPoint: recognizer.location(in: self)) }
        session.click(.left)
    }

    @objc private func handleSecondaryTap(_ recognizer: UITapGestureRecognizer) {
        if session.pointerMode == .touch { movePointer(toViewPoint: recognizer.location(in: self)) }
        session.click(.right)
    }

    @objc private func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
        let delta = takeDelta(recognizer)
        if isPinching { return panViewport(by: delta) }
        if recognizer.state == .began, session.pointerMode == .touch {
            movePointer(toViewPoint: recognizer.location(in: self))
        }
        session.scroll(by: delta, phase: ScrollPhase(recognizer.state))
    }

    @objc private func handleThreeFingerPan(_ recognizer: UIPanGestureRecognizer) {
        panViewport(by: takeDelta(recognizer))
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .began || recognizer.state == .changed else {
            isPinching = false
            return
        }
        if !isPinching {
            guard abs(recognizer.scale - 1) > Self.pinchThreshold else { return }
            isPinching = true
            recognizer.scale = 1
        }
        viewport.zoom(by: recognizer.scale, around: pixels(recognizer.location(in: self)))
        recognizer.scale = 1
        setNeedsRender()
    }

    @objc private func handleWheel(_ recognizer: UIPanGestureRecognizer) {
        session.scroll(by: takeDelta(recognizer), phase: ScrollPhase(recognizer.state))
    }

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        if recognizer.state == .began || recognizer.state == .changed {
            movePointer(toViewPoint: recognizer.location(in: self))
        }
    }

    private func panViewport(by delta: CGPoint) {
        viewport.pan(by: pixels(delta))
        setNeedsRender()
    }

    // MARK: Mouse and trackpad

    private func followMouse(_ touches: Set<UITouch>, _ event: UIEvent?) {
        guard let touch = touches.first(where: { $0.type == .indirectPointer }) else { return }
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
        if !isFirstResponder { becomeFirstResponder() }
        followMouse(touches, event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { followMouse(touches, event) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { followMouse(touches, event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { followMouse(touches, event) }

    // MARK: Hardware keyboard

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = presses
        for press in presses {
            guard let key = press.key, let keysym = keysym(for: key) else { continue }
            unhandled.remove(press)
            pressedKeys[key.keyCode] = keysym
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
        let isShortcut = !key.modifierFlags.isDisjoint(with: [.command, .control, .alternate])
        let text = isShortcut ? key.charactersIgnoringModifiers : key.characters
        return text.unicodeScalars.first.flatMap(Keysym.character)
    }

    private func startKeyRepeat(_ code: UIKeyboardHIDUsage, _ keysym: UInt32) {
        stopKeyRepeat()
        let task = Task { [weak self] in
            try? await Task.sleep(for: Self.keyRepeatDelay)
            while !Task.isCancelled {
                self?.session.setKey(keysym, isDown: true)
                try? await Task.sleep(for: Self.keyRepeatInterval)
            }
        }
        keyRepeat = (code, task)
    }

    private func stopKeyRepeat() {
        keyRepeat?.task.cancel()
        keyRepeat = nil
    }

    func releaseHardwareKeys() {
        stopKeyRepeat()
        pressedKeys = [:]
        session.releaseAllKeys()
    }

    // MARK: Software keyboard

    override var canBecomeFirstResponder: Bool { true }
    override var inputView: UIView? { session.isKeyboardVisible ? nil : hiddenKeyboard }

    var hasText: Bool { true }
    var autocorrectionType: UITextAutocorrectionType { get { .no } set {} }
    var autocapitalizationType: UITextAutocapitalizationType { get { .none } set {} }
    var spellCheckingType: UITextSpellCheckingType { get { .no } set {} }
    var smartQuotesType: UITextSmartQuotesType { get { .no } set {} }
    var smartDashesType: UITextSmartDashesType { get { .no } set {} }
    var smartInsertDeleteType: UITextSmartInsertDeleteType { get { .no } set {} }

    func insertText(_ text: String) { session.type(text) }
    func deleteBackward() { session.press(Keysym.backspace) }

    func keyboardVisibilityChanged() {
        if !isFirstResponder { becomeFirstResponder() }
        reloadInputViews()
    }

    override func resignFirstResponder() -> Bool {
        let didResign = super.resignFirstResponder()
        if didResign {
            releaseHardwareKeys()
            if session.isKeyboardVisible, window != nil {
                DispatchQueue.main.async { [session] in session.isKeyboardVisible = false }
            }
        }
        return didResign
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

extension RemoteDisplayView: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ first: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith second: UIGestureRecognizer
    ) -> Bool {
        func isTwoFingerPan(_ recognizer: UIGestureRecognizer) -> Bool {
            (recognizer as? UIPanGestureRecognizer)?.minimumNumberOfTouches == 2
        }
        return first is UIPinchGestureRecognizer && isTwoFingerPan(second)
            || second is UIPinchGestureRecognizer && isTwoFingerPan(first)
    }
}

extension RemoteDisplayView: UIPointerInteractionDelegate {
    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        .hidden()
    }
}
