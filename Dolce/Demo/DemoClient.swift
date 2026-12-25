import CoreGraphics
import Foundation
import Network

/// A Mac that exists only in Dolce. A person can try the controls, and nothing goes to the network.
final class DemoClient: RemoteClient, @unchecked Sendable {
    private static let frameInterval: DispatchTimeInterval = .milliseconds(16)

    private let onEvent: @Sendable (RFBEvent) -> Void
    /// Only this queue uses the variables below.
    private let queue = DispatchQueue(label: "dolce.demo", qos: .userInteractive)
    private var desktop: DemoDesktop
    private var display: VirtualDisplay
    private let pixelsPerPoint: CGFloat
    private var store: FrameStore?
    private var isDrawingPlanned = false
    private var isStopped = false
    private var showsTextPointer = false
    private var heldModifiers: Set<UInt32> = []
    private var copiedText = ""

    /// A small screen needs a larger scale to show legible text.
    init(_ request: ClientRequest, scale: CGFloat = 1) {
        onEvent = request.onEvent
        display = request.display
        pixelsPerPoint = CGFloat(VirtualDisplay.density) * scale
        desktop = DemoDesktop(size: .zero)
        desktop.resize(to: size)
    }

    private var size: CGSize {
        CGSize(width: CGFloat(display.width) / pixelsPerPoint, height: CGFloat(display.height) / pixelsPerPoint)
    }

    func start() {
        queue.async { [self] in
            guard let store = newStore() else { return }
            onEvent(.connected(name: "", store))
            onEvent(.cursorShape(.arrow))
            onEvent(.framePresented)
        }
    }

    func stop() { queue.async { [self] in isStopped = true } }

    func send(_ message: Data) { queue.async { [self] in handle([UInt8](message)) } }
    func deliver(_ message: Data) async { send(message) }
    func setPictureScale(_ scale: Double) {}
    func requestDisplays() {}
    func selectDisplay(_ id: MacDisplay.ID?) {}
    var interface: NWInterface.InterfaceType? { .loopback }

    func setDisplay(_ newDisplay: VirtualDisplay) {
        queue.async { [self] in
            guard !isStopped, newDisplay != display else { return }
            display = newDisplay
            desktop.resize(to: size)
            guard let store = newStore() else { return }
            onEvent(.desktopReplaced(store))
            onEvent(.framePresented)
        }
    }

    func sendPointer(x: Int, y: Int, buttons: PointerButtons) {
        queue.async { [self] in
            let point = CGPoint(x: CGFloat(x) / pixelsPerPoint, y: CGFloat(y) / pixelsPerPoint)
            if desktop.pointerChanged(to: point, buttons: buttons) { planDrawing() }
            tellPractice()
            guard desktop.isPointerOverText != showsTextPointer else { return }
            showsTextPointer = desktop.isPointerOverText
            onEvent(.cursorShape(showsTextPointer ? .text : .arrow))
        }
    }

    private func handle(_ message: [UInt8]) {
        guard !isStopped, let type = message.first else { return }
        switch type {
        case 3: onEvent(.framePresented)
        case 4: handleKey(message.bigEndian(at: 4, as: UInt32.self), isDown: message[1] == 1)
        case 0x17:
            desktop.scroll(by: CGFloat(message.bigEndian(at: 30, as: Int32.self)))
            tellPractice()
            planDrawing()
        case AppleMessage.pasteboard: copiedText = Self.text(in: message) ?? copiedText
        default: break
        }
    }

    private func handleKey(_ keysym: UInt32, isDown: Bool) {
        if ModifierKey.allCases.contains(where: { $0.keysym == keysym }) {
            if isDown { heldModifiers.insert(keysym) } else { heldModifiers.remove(keysym) }
            return
        }
        guard isDown else { return }
        if heldModifiers.contains(ModifierKey.command.keysym) {
            if keysym == Keysym.c { onEvent(.clipboard(Clipboard(text: desktop.note))) }
            if keysym == Keysym.v { desktop.type(copiedText) }
        } else if keysym == Keysym.backspace {
            desktop.deleteCharacter()
        } else if let character = Self.character(keysym), !heldModifiers.contains(ModifierKey.control.keysym) {
            desktop.type(String(character))
        }
        tellPractice()
        planDrawing()
    }

    private func tellPractice() {
        if let lesson = desktop.takePracticedLesson() { onEvent(.practiced(lesson)) }
    }

    private static func character(_ keysym: UInt32) -> Character? {
        switch keysym {
        case Keysym.returnKey, Keysym.keypadEnter: "\n"
        case Keysym.tab: "\t"
        case 0x20...0x7E, 0xA0...0xFF: Unicode.Scalar(keysym).map(Character.init)
        case 0x0100_0100...0x0110_FFFF: Unicode.Scalar(keysym & 0xFF_FFFF).map(Character.init)
        default: nil
        }
    }

    private static func text(in message: [UInt8]) -> String? {
        guard message.count >= 16 else { return nil }
        let archive = message.withUnsafeBytes { bytes in
            try? Inflater.inflate(UnsafeRawBufferPointer(rebasing: bytes[16...]), size: Int(message.bigEndian(at: 8, as: UInt32.self)))
        }
        return archive.map(PasteboardArchive.decode)?.items.first?[Clipboard.textType].map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: Drawing

    private func newStore() -> FrameStore? {
        do {
            let store = try FrameStore(width: display.width, height: display.height)
            self.store = store
            draw()
            return store
        } catch {
            onEvent(.ended(error))
            return nil
        }
    }

    /// Many inputs in one frame need only one picture.
    private func planDrawing() {
        guard !isDrawingPlanned else { return }
        isDrawingPlanned = true
        queue.asyncAfter(deadline: .now() + Self.frameInterval) { [self] in
            isDrawingPlanned = false
            guard !isStopped else { return }
            draw()
            onEvent(.framePresented)
        }
    }

    private func draw() {
        guard let store, let context = CGContext(
            data: store.pixels, width: store.columns, height: store.rows, bitsPerComponent: 8, bytesPerRow: store.columns * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        context.translateBy(x: 0, y: CGFloat(store.rows))
        context.scaleBy(x: pixelsPerPoint, y: -pixelsPerPoint)
        desktop.draw(in: context)
        store.arrival = Profiling.uptime
        store.markChanged(store.bounds)
        _ = store.presentChanges()
    }
}

extension CursorShape {
    static let arrow = DesktopRenderer.arrow

    static let text: CursorShape = {
        let (width, height) = (18, 40)
        var pixels = [UInt32](repeating: 0, count: width * height)
        func fill(_ columns: Range<Int>, _ rows: Range<Int>) {
            for row in rows { for column in columns { pixels[row * width + column] = 0xFF00_0000 } }
        }
        fill(8..<10, 0..<height)
        fill(2..<16, 0..<3)
        fill(2..<16, height - 3..<height)
        return CursorShape(
            width: width, height: height, hotspotX: width / 2, hotspotY: height / 2, pixelsPerPoint: 2, premultipliedBGRA: pixels
        )
    }()
}
