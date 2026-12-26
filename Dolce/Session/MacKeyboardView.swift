import UIKit

private final class KeyElement: UIAccessibilityElement {
    var press: () -> Void = {}

    override func accessibilityActivate() -> Bool {
        press()
        return true
    }
}

/// A keyboard that is also a trackpad. A tap types the key. A slide moves the pointer or scrolls.
final class MacKeyboardView: UIView {
    private enum Mode: Equatable {
        case key, accents, pointer, button
        /// Nil scrolls in the two directions.
        case scroll(ScrollAxis?)

        var isScroll: Bool {
            if case .scroll = self { true } else { false }
        }
    }

    private struct Track {
        var key: MacKey?
        var start: CGPoint
        var last: CGPoint
        var time: TimeInterval
        var velocity = CGPoint.zero
        var mode: Mode
        /// A later slide or release of this touch types nothing.
        var hasRepeated = false
        var order = 0
        var accent = 0
    }

    private static let slideDistance: CGFloat = 10
    private static let repeatDelay: TimeInterval = 0.4
    private static let repeatInterval: TimeInterval = 0.06
    private static let accentDelay: TimeInterval = 0.4
    private static let labelMargin: CGFloat = 5

    private let session: RemoteSession
    var halves: SessionLayout.KeyboardHalves? { didSet { if halves != oldValue { endTouches() } } }
    private var tracks: [UITouch: Track] = [:]
    private var showsSymbols = false { didSet { keysChanged() } }
    private var isShifted = false { didSet { keysChanged() } }
    private var keyRepeat: Timer?
    private var accentHold: Timer?
    private var pressCount = 0
    /// The picture can hold a button at the same time. A key must not release it.
    private var heldButtons: PointerButtons = []

    init(session: RemoteSession) {
        self.session = session
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        let hardwareScroll = UIPanGestureRecognizer(target: self, action: #selector(handleHardwareScroll))
        hardwareScroll.allowedScrollTypesMask = .all
        hardwareScroll.allowedTouchTypes = []
        addGestureRecognizer(hardwareScroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Storyboards are not used") }

    private var layout: MacKeyboardLayout {
        MacKeyboardLayout(
            size: bounds.size, halves: halves, letters: session.letterLayout, showsSymbols: showsSymbols, isShifted: isShifted
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        keysChanged()
    }

    /// The same number of keys keeps its elements. Thus, VoiceOver stays on the same key.
    func keysChanged() {
        setNeedsDisplay()
        let places = layout.places
        var elements = accessibilityElements as? [KeyElement] ?? []
        if elements.count != places.count { elements = places.map { _ in KeyElement(accessibilityContainer: self) } }
        for (element, place) in zip(elements, places) {
            element.accessibilityLabel = place.key.name(showsSymbols: showsSymbols)
            element.accessibilityFrameInContainerSpace = place.frame
            element.accessibilityTraits = isOn(place.key) ? [.keyboardKey, .selected] : .keyboardKey
            element.press = { [weak self] in self?.pressFromAccessibility(place.key) }
            element.accessibilityCustomActions = accentActions(for: place.key)
        }
        accessibilityElements = elements
    }

    private func accentActions(for key: MacKey) -> [UIAccessibilityCustomAction]? {
        guard case .character(let character) = key else { return nil }
        return KeyAccents.variants(of: character).map { accent in
            UIAccessibilityCustomAction(name: String(accent)) { [weak self] _ in
                self?.activate(.character(accent))
                return true
            }
        }
    }

    private func pressFromAccessibility(_ key: MacKey) {
        switch key {
        case .leftButton: session.click(.left)
        case .rightButton: session.click(.right)
        default: activate(key)
        }
    }

    private var isSliding: Bool { tracks.values.contains { $0.mode == .pointer || $0.mode.isScroll } }

    // MARK: Touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let layout = layout
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            let point = touch.location(in: self)
            let key = layout.key(at: point)
            tracks[touch] = Track(
                key: key, start: point, last: point, time: touch.timestamp, mode: key?.isButton == true ? .button : .key,
                order: pressCount
            )
            pressCount += 1
            if let key, key.repeats { startRepeat(of: key, for: touch) }
            holdForAccents(touch)
        }
        sendButtons()
        redraw(Set(touches.compactMap { tracks[$0]?.key }))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard var track = tracks[touch], track.mode != .button else { continue }
            let point = touch.location(in: self)
            if track.mode == .accents {
                let accent = accents(of: track)?.index(at: point.x) ?? 0
                guard accent != track.accent else { continue }
                tracks[touch]?.accent = accent
                setNeedsDisplay()
                continue
            }
            if track.mode == .key {
                guard hypot(point.x - track.start.x, point.y - track.start.y) > Self.slideDistance else { continue }
                tracks[touch] = track
                beginSlide(of: touch)
                guard let begun = tracks[touch] else { continue }
                track = begun
                track.last = point
                track.time = touch.timestamp
                tracks[touch] = track
                continue
            }
            let delta = CGPoint(x: point.x - track.last.x, y: point.y - track.last.y)
            let seconds = max(touch.timestamp - track.time, 0.001)
            track.velocity = CGPoint(x: delta.x / seconds, y: delta.y / seconds)
            track.last = point
            track.time = touch.timestamp
            tracks[touch] = track
            slide(track, by: delta)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches, isCancelled: false) }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches, isCancelled: true) }

    private func end(_ touches: Set<UITouch>, isCancelled: Bool) {
        let wasSliding = isSliding
        let released = Set(touches.compactMap { tracks[$0]?.key })
        for touch in touches.sorted(by: { tracks[$0]?.order ?? 0 < tracks[$1]?.order ?? 0 }) {
            guard let track = tracks.removeValue(forKey: touch) else { continue }
            switch track.mode {
            case .key:
                guard !isCancelled else { break }
                typeKeysPressed(before: track)
                if !track.hasRepeated, let key = key(of: track) { activate(key) }
            case .accents:
                setNeedsDisplay()
                if !isCancelled, let accents = accents(of: track) { activate(.character(accents.options[track.accent])) }
            case .scroll(let axis):
                guard !tracks.values.contains(where: { $0.mode.isScroll }) else { break }
                let velocity = isCancelled ? .zero : axis?.part(of: track.velocity) ?? track.velocity
                let gain = Self.scrollGain(track.velocity)
                session.display?.trackpadScrollEnded(velocity: CGPoint(x: velocity.x * gain, y: velocity.y * gain))
            case .button, .pointer:
                break
            }
        }
        if !tracks.values.contains(where: { $0.key?.repeats == true && $0.mode == .key }) { stopRepeat() }
        sendButtons()
        if wasSliding == isSliding { redraw(released) } else { setNeedsDisplay() }
    }

    /// Shift can change the keys after the press.
    private func key(of track: Track) -> MacKey? { layout.key(at: track.start) }

    /// A fast person presses the next key before the release of the last key. The text keeps the order of the presses.
    private func typeKeysPressed(before track: Track) {
        let earlier = tracks.filter { $0.value.mode == .key && $0.value.order < track.order && !$0.value.hasRepeated }
        for (touch, held) in earlier.sorted(by: { $0.value.order < $1.value.order }) {
            tracks[touch]?.hasRepeated = true
            if let key = key(of: held) { activate(key) }
        }
    }

    /// Two fingers scroll. One finger moves the pointer.
    private func beginSlide(of touch: UITouch) {
        stopRepeat()
        accentHold?.invalidate()
        guard let track = tracks[touch] else { return }
        let fingers = tracks.filter { ![.button, .accents].contains($0.value.mode) }
        if fingers.count >= 2 {
            let isScrolling = fingers.values.contains { $0.mode.isScroll }
            let point = touch.location(in: self)
            let axis = ScrollAxis(of: CGPoint(x: point.x - track.start.x, y: point.y - track.start.y))
            let mode = fingers.values.map(\.mode).first(where: \.isScroll) ?? .scroll(axis)
            for finger in fingers.keys { tracks[finger]?.mode = mode }
            if !isScrolling { session.display?.trackpadScrolled(by: .zero, phase: .began) }
        } else {
            tracks[touch]?.mode = .pointer
        }
        setNeedsDisplay()
    }

    /// The keyboard is short. Thus, a fast slide scrolls farther.
    private static func scrollGain(_ velocity: CGPoint) -> CGFloat { 1 + min(hypot(velocity.x, velocity.y) / 600, 2) }

    private func slide(_ track: Track, by delta: CGPoint) {
        switch track.mode {
        case .pointer:
            session.display?.trackpadMoved(by: delta, speed: hypot(track.velocity.x, track.velocity.y))
        case .scroll(let axis):
            let fingers = CGFloat(max(1, tracks.values.filter { $0.mode.isScroll }.count))
            let part = axis?.part(of: delta) ?? delta
            let gain = Self.scrollGain(track.velocity) / fingers
            session.display?.trackpadScrolled(by: CGPoint(x: part.x * gain, y: part.y * gain), phase: .changed)
        case .key, .accents, .button:
            break
        }
    }

    @objc private func handleHardwareScroll(_ recognizer: UIPanGestureRecognizer) {
        let delta = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        switch recognizer.state {
        case .began: session.display?.trackpadScrolled(by: delta, phase: .began)
        case .changed: session.display?.trackpadScrolled(by: delta, phase: .changed)
        case .ended: session.display?.trackpadScrollEnded(velocity: recognizer.velocity(in: self))
        default: session.display?.trackpadScrollEnded(velocity: .zero)
        }
    }

    private func sendButtons() {
        var buttons: PointerButtons = []
        for track in tracks.values where track.mode == .button {
            buttons.insert(track.key == .leftButton ? .left : .right)
        }
        guard buttons != heldButtons else { return }
        heldButtons = buttons
        session.setButtons(buttons)
    }

    // MARK: Keys

    private func activate(_ key: MacKey) {
        switch key {
        case .character(let character):
            session.type(String(character))
            if isShifted { isShifted = false }
        case .special(let keysym, _):
            session.press(keysym, with: isShifted ? [.shift] : [])
            if isShifted { isShifted = false }
        case .modifier(let modifier):
            session.toggleSticky(modifier)
        case .shift:
            isShifted.toggle()
        case .symbols:
            showsSymbols.toggle()
            isShifted = false
        case .space:
            session.type(" ")
        case .dictate:
            session.toggleDictation()
        case .hide:
            session.isKeyboardVisible = false
        case .leftButton, .rightButton:
            break
        }
    }

    private func startRepeat(of key: MacKey, for touch: UITouch) {
        stopRepeat()
        keyRepeat = Timer.scheduledTimer(withTimeInterval: Self.repeatDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.keyRepeat = Timer.scheduledTimer(withTimeInterval: Self.repeatInterval, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.tracks[touch]?.mode == .key else { return }
                        self.tracks[touch]?.hasRepeated = true
                        self.activate(key)
                    }
                }
            }
        }
    }

    /// A key that types a shortcut must not wait for an accent.
    private func holdForAccents(_ touch: UITouch) {
        accentHold?.invalidate()
        guard let track = tracks[touch], accents(of: track) != nil, session.stickyModifiers.isEmpty else { return }
        accentHold = Timer.scheduledTimer(withTimeInterval: Self.accentDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let track = self.tracks[touch], track.mode == .key, !track.hasRepeated else { return }
                self.tracks[touch]?.mode = .accents
                self.setNeedsDisplay()
            }
        }
    }

    private func accents(of track: Track) -> KeyAccents? {
        guard let place = layout.place(at: track.start), case .character(let character) = place.key else { return nil }
        let area = halves.map { $0.left.contains(track.start) ? $0.left : $0.right } ?? bounds
        return KeyAccents(of: character, at: place.frame, in: area)
    }

    private func stopRepeat() {
        keyRepeat?.invalidate()
        keyRepeat = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { endTouches() }
    }

    private func endTouches() {
        stopRepeat()
        accentHold?.invalidate()
        if tracks.values.contains(where: { $0.mode.isScroll }) { session.display?.trackpadScrollEnded(velocity: .zero) }
        tracks = [:]
        sendButtons()
    }

    /// The picture is between the halves, and gets its own touches.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let halves else { return super.point(inside: point, with: event) }
        return halves.left.contains(point) || halves.right.contains(point)
    }

    // MARK: Drawing

    /// One key redraws much faster than all keys.
    private func redraw(_ keys: Set<MacKey>) {
        for place in layout.places where keys.contains(place.key) { setNeedsDisplay(place.frame.insetBy(dx: -1, dy: -1)) }
    }

    override func draw(_ rect: CGRect) {
        let layout = layout
        let pressed = Set(tracks.values.filter { [.key, .button].contains($0.mode) }.compactMap(\.key))
        let labelOpacity: CGFloat = isSliding ? 0.25 : 1
        for place in layout.places where place.frame.intersects(rect) {
            let isOn = isOn(place.key)
            let isPlain = if case .character = place.key { true } else { place.key == .space }
            let fill: UIColor = pressed.contains(place.key) ? .white.withAlphaComponent(0.45)
                : isOn ? .white : .white.withAlphaComponent(isPlain ? 0.2 : 0.11)
            fill.setFill()
            UIBezierPath(roundedRect: place.frame, cornerRadius: 7).fill()
            let color = (isOn ? UIColor.black : .white).withAlphaComponent(labelOpacity)
            drawLabel(of: place.key, in: place.frame, color: color)
        }
        for track in tracks.values where track.mode == .accents { drawAccents(of: track) }
    }

    private func drawAccents(of track: Track) {
        guard let accents = accents(of: track) else { return }
        UIColor(white: 0.25, alpha: 1).setFill()
        UIBezierPath(roundedRect: accents.frame, cornerRadius: 9).fill()
        for (index, (option, frame)) in zip(accents.options, accents.frames).enumerated() {
            let isSelected = index == track.accent
            if isSelected {
                UIColor.white.setFill()
                UIBezierPath(roundedRect: frame.insetBy(dx: 2, dy: 2), cornerRadius: 7).fill()
            }
            drawLabel(of: .character(option), in: frame, color: isSelected ? .black : .white)
        }
    }

    private func isOn(_ key: MacKey) -> Bool {
        switch key {
        case .modifier(let modifier): session.stickyModifiers.contains(modifier)
        case .shift: isShifted
        case .symbols: showsSymbols
        case .dictate: session.dictation.isOn
        default: false
        }
    }

    private func drawLabel(of key: MacKey, in frame: CGRect, color: UIColor) {
        let text: String? = switch key {
        case .character(let character): String(character)
        case .symbols: showsSymbols ? "ABC" : "123"
        case .leftButton: String(localized: "Click")
        case .rightButton: String(localized: "Right")
        default: nil
        }
        if let text {
            let isCharacter = if case .character = key { true } else { false }
            let font = UIFont.systemFont(ofSize: isCharacter ? min(22, frame.height * 0.48) : 13, weight: isCharacter ? .regular : .medium)
            let fullWidth = text.size(withAttributes: [.font: font]).width
            let fit = min(1, (frame.width - 2 * Self.labelMargin) / fullWidth)
            let fittedFont = isCharacter ? font : font.withSize(font.pointSize * fit)
            let string = NSAttributedString(string: text, attributes: [.font: fittedFont, .foregroundColor: color])
            let size = string.size()
            return string.draw(at: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
        }
        let symbolName = switch key {
        case .special(_, let symbolName): symbolName
        case .modifier(let modifier): modifier.symbolName
        case .shift: isShifted ? "shift.fill" : "shift"
        case .space: "space"
        case .dictate: "mic"
        default: "keyboard.chevron.compact.down"
        }
        drawSymbol(symbolName, in: frame, color: color)
    }

    private func drawSymbol(_ symbolName: String, in frame: CGRect, color: UIColor) {
        let configuration = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        guard let image = UIImage(systemName: symbolName, withConfiguration: configuration)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        image.draw(at: CGPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2))
    }
}
