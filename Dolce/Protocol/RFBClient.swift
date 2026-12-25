import CoreGraphics
import Foundation
import Network
import Synchronization

/// Only the protocol thread uses the decoder state. You can call the send functions from all threads.
final class RFBClient: RemoteClient, @unchecked Sendable {
    private static let connectTimeout: TimeInterval = 15
    static let answerTimeout: TimeInterval = 15
    private static let maximumMessageLength = 64 << 20
    private static let corner = PixelRectangle(x: 0, y: 0, width: 16, height: 16)

    private let stream: ByteStream
    private let credentials: Credentials
    private let visiblePixels: CGSize
    private let onEvent: @Sendable (RFBEvent) -> Void
    private let zrleInflater = Inflater()
    private let zlibInflater = Inflater()
    private let pointerImages = PointerImageDecoder(desktopPixelsPerPixel: 1)
    private var eventForFirstFrame: RFBEvent?
    /// A new store is black until the Mac fills it.
    private var pixelsBeforeReplacement = 0
    private let scale = Mutex(PictureScale(width: 1, height: 1))
    /// Input before the end of the login would damage the login messages.
    private let acceptsInput = Mutex(false)
    private static let displayRefreshRate = 60
    /// Only the Screen Sharing of Apple knows the display request. Other servers stop the connection.
    private let makesDisplays = Mutex(false)

    init(
        transport: any Transport, credentials: Credentials, visiblePixels: CGSize, answerTimeout: TimeInterval = RFBClient.answerTimeout,
        onEvent: @escaping @Sendable (RFBEvent) -> Void
    ) {
        stream = ByteStream(transport: transport, answerTimeout: answerTimeout)
        self.credentials = credentials
        self.visiblePixels = visiblePixels
        self.onEvent = onEvent
    }

    func start() {
        let thread = Thread { [self] in
            do {
                var store = try connect()
                let appleMessages = AppleMessageReader(reader: stream, send: stream.send, onEvent: onEvent)
                while true { try handleMessage(&store, appleMessages) }
            } catch {
                stream.close()
                onEvent(.ended(error))
            }
        }
        thread.name = "dolce.protocol"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() { stream.close() }

    var interface: NWInterface.InterfaceType? { stream.interface }

    func send(_ message: Data) {
        if acceptsInput.withLock({ $0 }) { stream.send(message) }
    }

    func deliver(_ message: Data) async {
        if acceptsInput.withLock({ $0 }) { await stream.deliver(message) }
    }

    func setDisplay(_ display: VirtualDisplay) {
        guard acceptsInput.withLock({ $0 }), makesDisplays.withLock({ $0 }) else { return }
        stream.send(display.configurationMessage(refreshRate: Self.displayRefreshRate))
    }

    /// The display list changes how the Mac tells its size. Thus, Dolce asks for the list only one time.
    func requestDisplays() {
        guard acceptsInput.withLock({ $0 }), makesDisplays.withLock({ $0 }) else { return }
        stream.send(ClientMessage.encodings(Encoding.withDisplays))
        stream.send(ClientMessage.updateRequest(Self.corner))
    }

    func selectDisplay(_ id: MacDisplay.ID?) {
        guard acceptsInput.withLock({ $0 }), makesDisplays.withLock({ $0 }) else { return }
        stream.send(AppleMessage.selectDisplay(id))
        let screen = scale.withLock {
            PixelRectangle(
                x: 0, y: 0, width: Int(Double($0.desktop.width) * $0.current), height: Int(Double($0.desktop.height) * $0.current)
            )
        }
        stream.send(ClientMessage.updateRequest(screen))
    }

    func setPictureScale(_ wanted: Double) {
        guard acceptsInput.withLock({ $0 }), let message = scale.withLock({ $0.change(to: wanted) }) else { return }
        stream.send(message)
        // The Mac tells the new size only together with an update.
        stream.send(ClientMessage.updateRequest(Self.corner))
    }

    func sendPointer(x: Int, y: Int, buttons: PointerButtons) {
        send(ClientMessage.pointer(x: x, y: y, buttons: buttons))
    }

    private func connect() throws -> FrameStore {
        try stream.open(timeout: Self.connectTimeout)
        let handshake = Handshake(stream: stream, credentials: credentials, dialect: .standard)
        _ = try handshake.logIn { banner in makesDisplays.withLock { $0 = banner == Handshake.Dialect.apple.rawValue } }
        let server = try handshake.openDesktop()
        let store = try FrameStore(width: server.width, height: server.height)
        eventForFirstFrame = .connected(name: String(decoding: server.name, as: UTF8.self), store)

        stream.send(AppleMessage.viewerInfo)
        stream.send(AppleMessage.controlMode)
        stream.send(AppleMessage.watchPasteboard)
        stream.send(ClientMessage.bgra32PixelFormat)
        stream.send(ClientMessage.encodings(Encoding.usual))
        let reduction = scale.withLock {
            $0 = PictureScale(width: server.width, height: server.height)
            return $0.fit(width: visiblePixels.width, height: visiblePixels.height)
        }
        if let reduction { stream.send(reduction) }
        startUpdates(of: store)
        acceptsInput.withLock { $0 = true }
        return store
    }

    private func handleMessage(_ store: inout FrameStore, _ appleMessages: AppleMessageReader) throws {
        let message = try stream.readUInt8()
        switch message {
        case 0: try handleUpdate(&store)
        case 1: try skipColorMap()
        case 2: break
        case 3: try handleClipboard()
        case AppleMessage.miscellaneousStatus: try appleMessages.readStatus()
        case AppleMessage.pasteboard: try appleMessages.readPasteboard()
        case AppleMessage.drag: try appleMessages.skipDrag()
        case AppleMessage.fileCopy: try appleMessages.readFileCopy()
        default: throw RFBError.corruptData("message \(message)")
        }
    }

    private func startUpdates(of store: FrameStore) {
        stream.send(ClientMessage.updateRequest(store.bounds))
        // For a physical display, a Mac answers normal requests late, but sends pushed updates immediately.
        stream.send(AppleMessage.pushUpdates(of: store.bounds, everyMicroseconds: 0))
    }

    private func handleUpdate(_ store: inout FrameStore) throws {
        let interval = Profiling.signposter.beginInterval("Update")
        defer { Profiling.signposter.endInterval("Update", interval) }
        _ = try stream.readUInt8()
        let rectangleCount = try stream.readUInt16()
        for _ in 0..<rectangleCount {
            let rectangle = PixelRectangle(
                x: Int(try stream.readUInt16()), y: Int(try stream.readUInt16()),
                width: Int(try stream.readUInt16()), height: Int(try stream.readUInt16())
            )
            let code = try stream.readInt32()
            guard let encoding = Encoding(rawValue: code) else { throw RFBError.corruptData("encoding \(code)") }
            switch encoding {
            case .zrle, .zlib, .raw:
                try decodePixels(encoding, rectangle: rectangle, into: store)
            case .pointerImage:
                let shape = try pointerImages.decode(
                    from: stream, hotspot: (rectangle.x, rectangle.y), width: rectangle.width, height: rectangle.height
                )
                if let shape { onEvent(.cursorShape(shape)) }
            case .displayInfo:
                try stream.skip(8)
                try stream.skip(Int(try stream.readUInt16()) * 28)
            case .displayLayout:
                let layout = try DisplayLayout(try stream.readBytes(Int(try stream.readUInt16())))
                stream.send(ClientMessage.encodings(Encoding.usual))
                startUpdates(of: store)
                onEvent(.displays(layout.displays))
            case .cursorShape:
                try decodeCursor(rectangle)
            case .cursorPosition:
                let scale = scale.withLock { $0.current }
                onEvent(.cursorPosition(x: Int(Double(rectangle.x) / scale), y: Int(Double(rectangle.y) / scale)))
            case .desktopSize:
                let desktop = scale.withLock {
                    $0.received(width: rectangle.width, height: rectangle.height)
                    return $0.desktop
                }
                store = try FrameStore(columns: rectangle.width, rows: rectangle.height, desktop: desktop)
                pixelsBeforeReplacement = rectangle.width * rectangle.height
                if case .connected(let name, _) = eventForFirstFrame {
                    eventForFirstFrame = .connected(name: name, store)
                } else {
                    eventForFirstFrame = .desktopReplaced(store)
                }
                startUpdates(of: store)
            }
        }
        store.arrival = Profiling.uptime
        guard store.presentChanges() else { return }
        if case .desktopReplaced = eventForFirstFrame, pixelsBeforeReplacement > 0 { return }
        if let event = eventForFirstFrame {
            eventForFirstFrame = nil
            stream.answerTimeout = nil
            onEvent(event)
        }
        onEvent(.framePresented)
    }

    private func decodePixels(_ encoding: Encoding, rectangle: PixelRectangle, into store: FrameStore) throws {
        guard rectangle.x + rectangle.width <= store.columns, rectangle.y + rectangle.height <= store.rows else {
            throw RFBError.corruptData("rectangle outside desktop")
        }
        switch encoding {
        case .zrle:
            let limit = ZRLEDecoder.inflatedLimit(width: rectangle.width, height: rectangle.height)
            let tiles = try zrleInflater.inflate(try readLength(), from: stream, limit: limit)
            try ZRLEDecoder.decode(tiles, into: store, rectangle: rectangle)
        case .zlib:
            let size = rectangle.width * rectangle.height * 4
            let pixels = try zlibInflater.inflate(try readLength(), from: stream, limit: size)
            guard pixels.count == size else { throw RFBError.corruptData("short rectangle") }
            for row in 0..<rectangle.height {
                store.copyRow(from: pixels, sourceRow: row, rectangle: rectangle)
            }
        default:
            for row in 0..<rectangle.height {
                let line = try stream.read(rectangle.width * 4)
                store.copyRow(from: line, sourceRow: 0, rectangle: PixelRectangle(
                    x: rectangle.x, y: rectangle.y + row, width: rectangle.width, height: 1
                ))
            }
        }
        store.markChanged(rectangle)
        pixelsBeforeReplacement -= rectangle.width * rectangle.height
    }

    private func decodeCursor(_ rectangle: PixelRectangle) throws {
        let (width, height) = (rectangle.width, rectangle.height)
        guard width <= 1024, height <= 1024 else { throw RFBError.corruptData("cursor size") }
        let colors = try stream.read(width * height * 4)
        var pixels = (0..<width * height).map { colors.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
        let maskStride = (width + 7) / 8
        let mask = try stream.read(maskStride * height)
        for row in 0..<height {
            for column in 0..<width {
                let isVisible = mask[row * maskStride + column / 8] >> (7 - column % 8) & 1 == 1
                let index = row * width + column
                pixels[index] = isVisible ? pixels[index] | 0xFF00_0000 : 0
            }
        }
        let scale = CGFloat(scale.withLock { $0.current })
        onEvent(.cursorShape(CursorShape(
            width: width, height: height, hotspotX: rectangle.x, hotspotY: rectangle.y,
            desktopPixelsPerPixel: 1 / scale, pixelsPerPoint: scale, premultipliedBGRA: pixels
        )))
    }

    private func skipColorMap() throws {
        _ = try stream.read(3)
        _ = try stream.read(Int(try stream.readUInt16()) * 6)
    }

    private func handleClipboard() throws {
        _ = try stream.read(3)
        let bytes = try stream.readBytes(try readLength())
        if let text = String(bytes: bytes, encoding: .isoLatin1), !text.isEmpty { onEvent(.clipboard(Clipboard(text: text))) }
    }

    private func readLength() throws -> Int {
        let length = Int(try stream.readUInt32())
        guard length <= Self.maximumMessageLength else { throw RFBError.corruptData("length \(length)") }
        return length
    }
}
