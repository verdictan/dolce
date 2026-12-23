import Foundation
import Network

/// Only the protocol thread uses the decoder state. You can call the send functions from all threads.
final class RFBClient: RemoteClient, @unchecked Sendable {
    private static let connectTimeout: TimeInterval = 15
    private static let maximumMessageLength = 64 << 20

    private let stream: ByteStream
    private let credentials: Credentials
    private let onEvent: @Sendable (RFBEvent) -> Void
    private let zrleInflater = Inflater()
    private let zlibInflater = Inflater()
    private let reducedColorInflater = Inflater()
    private var motion: MotionPolicy?
    private var eventForFirstFrame: RFBEvent?

    init(endpoint: NWEndpoint, credentials: Credentials, onEvent: @escaping @Sendable (RFBEvent) -> Void) {
        stream = ByteStream(endpoint: endpoint)
        self.credentials = credentials
        self.onEvent = onEvent
    }

    func start() {
        let thread = Thread { [self] in
            do {
                try run()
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

    func send(_ message: Data) { stream.send(message) }

    func sendPointer(x: Int, y: Int, buttons: PointerButtons) {
        stream.send(ClientMessage.pointer(x: x, y: y, buttons: buttons))
    }

    private func run() throws {
        try stream.open(timeout: Self.connectTimeout)
        let handshake = Handshake(stream: stream, credentials: credentials, dialect: .standard)
        _ = try handshake.logIn()
        let server = try handshake.openDesktop()
        var store = try FrameStore(width: server.width, height: server.height)
        eventForFirstFrame = .connected(name: String(decoding: server.name, as: UTF8.self), store)

        stream.send(AppleMessage.viewerInfo)
        stream.send(AppleMessage.controlMode)
        stream.send(AppleMessage.watchPasteboard)
        stream.send(ClientMessage.bgra32PixelFormat)
        stream.send(ClientMessage.encodings(Encoding.exactColor))
        startUpdates(of: store)
        motion = MotionPolicy { [stream] change in
            switch change {
            case .startReducedColor:
                stream.send(ClientMessage.encodings(Encoding.reducedColor))
            case .restoreExactColor(let area):
                stream.send(ClientMessage.encodings(Encoding.exactColor))
                if let area { stream.send(ClientMessage.updateRequest(area)) }
            }
        }

        let appleMessages = AppleMessageReader(reader: stream, send: stream.send, onEvent: onEvent)
        while true {
            let message = try stream.readUInt8()
            switch message {
            case 0: try handleUpdate(&store)
            case 1: try skipColorMap()
            case 2: break
            case 3: try handleClipboard()
            case AppleMessage.miscellaneousStatus: try appleMessages.readStatus()
            case AppleMessage.pasteboard: try appleMessages.readPasteboard()
            case AppleMessage.drag: try appleMessages.skipDrag()
            default: throw RFBError.corruptData("message \(message)")
            }
        }
    }

    private func startUpdates(of store: FrameStore) {
        stream.send(ClientMessage.updateRequest(store.bounds))
        // For a physical display, a Mac answers normal requests late, but sends pushed updates immediately.
        stream.send(AppleMessage.pushUpdates(of: store.bounds, everyMicroseconds: 0))
    }

    private func handleUpdate(_ store: inout FrameStore) throws {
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
            case .zrle, .zlib, .raw, .zlibRGB555:
                try decodePixels(encoding, rectangle: rectangle, into: store)
            case .cursorShape:
                try decodeCursor(rectangle)
            case .cursorPosition:
                onEvent(.cursorPosition(x: rectangle.x, y: rectangle.y))
            case .desktopSize:
                store = try FrameStore(width: rectangle.width, height: rectangle.height)
                if case .connected(let name, _) = eventForFirstFrame {
                    eventForFirstFrame = .connected(name: name, store)
                } else {
                    eventForFirstFrame = .desktopReplaced(store)
                }
                motion?.forgetArea()
                startUpdates(of: store)
            }
        }
        guard store.presentChanges() else { return }
        if let event = eventForFirstFrame {
            eventForFirstFrame = nil
            onEvent(event)
        }
        onEvent(.framePresented)
    }

    private func decodePixels(_ encoding: Encoding, rectangle: PixelRectangle, into store: FrameStore) throws {
        guard rectangle.x + rectangle.width <= store.width, rectangle.y + rectangle.height <= store.height else {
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
        case .zlibRGB555:
            let size = rectangle.width * rectangle.height * 2
            let pixels = try reducedColorInflater.inflate(try readLength(), from: stream, limit: size)
            guard pixels.count == size else { throw RFBError.corruptData("short rectangle") }
            for row in 0..<rectangle.height {
                store.expandRow(fromRGB555: pixels, sourceRow: row, rectangle: rectangle)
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
        motion?.received(rectangle, inReducedColor: encoding == .zlibRGB555)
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
        onEvent(.cursorShape(CursorShape(
            width: width, height: height, hotspotX: rectangle.x, hotspotY: rectangle.y, premultipliedBGRA: pixels
        )))
    }

    private func skipColorMap() throws {
        _ = try stream.read(3)
        _ = try stream.read(Int(try stream.readUInt16()) * 6)
    }

    private func handleClipboard() throws {
        _ = try stream.read(3)
        let bytes = try stream.readBytes(try readLength())
        if let text = String(bytes: bytes, encoding: .isoLatin1), !text.isEmpty { onEvent(.clipboard(text)) }
    }

    private func readLength() throws -> Int {
        let length = Int(try stream.readUInt32())
        guard length <= Self.maximumMessageLength else { throw RFBError.corruptData("length \(length)") }
        return length
    }
}
