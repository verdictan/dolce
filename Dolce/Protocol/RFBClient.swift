import Foundation
import Network

struct CursorShape: Sendable {
    var width: Int
    var height: Int
    var hotspotX: Int
    var hotspotY: Int
    var premultipliedBGRA: [UInt32]
}

enum RFBEvent: Sendable {
    case connected(name: String, FrameStore)
    case desktopReplaced(FrameStore)
    case framePresented
    case cursorShape(CursorShape)
    case cursorPosition(x: Int, y: Int)
    case clipboard(String)
    case ended(any Error)
}

/// Decoder state belongs to the protocol thread. Send functions are safe from any thread.
final class RFBClient: @unchecked Sendable {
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

    private func run() throws {
        try stream.open(timeout: Self.connectTimeout)
        try negotiateVersion()
        try logIn()
        let (name, initialStore) = try initialize()
        var store = initialStore
        eventForFirstFrame = .connected(name: name, store)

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

        while true {
            let message = try stream.readUInt8()
            switch message {
            case 0: try handleUpdate(&store)
            case 1: try skipColorMap()
            case 2: break
            case 3: try handleClipboard()
            default: throw RFBError.corruptData("message \(message)")
            }
        }
    }

    private func negotiateVersion() throws {
        let banner = String(decoding: try stream.read(12), as: UTF8.self)
        guard banner.hasPrefix("RFB 003.") else { throw RFBError.notScreenSharing }
        stream.send(Data("RFB 003.008\n".utf8))
    }

    private func logIn() throws {
        let count = Int(try stream.readUInt8())
        guard count > 0 else { throw RFBError.refused(try readText()) }
        let offered = try stream.readBytes(count)
        let method = try Authentication.select(from: offered, credentials: credentials)
        stream.send(Data([method.rawValue]))
        try Authentication.perform(method, credentials: credentials, stream: stream)

        let result: UInt32
        do {
            result = try stream.readUInt32()
        } catch RFBError.disconnected {
            throw RFBError.loginFailed("")
        }
        guard result == 0 else { throw RFBError.loginFailed((try? readText()) ?? "") }
    }

    private func initialize() throws -> (String, FrameStore) {
        let sharedSession: UInt8 = 1
        stream.send(Data([sharedSession]))
        let width = Int(try stream.readUInt16())
        let height = Int(try stream.readUInt16())
        _ = try stream.read(16)
        let name = try readText()
        return (name, try FrameStore(width: width, height: height))
    }

    private func startUpdates(of store: FrameStore) {
        stream.send(ClientMessage.updateRequest(store.bounds))
        stream.send(ClientMessage.pushUpdates(of: store.bounds))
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
        var pixels = try stream.read(width * height * 4).withMemoryRebound(to: UInt32.self) { Array($0) }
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

    private func readText() throws -> String {
        String(decoding: try stream.read(try readLength()), as: UTF8.self)
    }

    private func readLength() throws -> Int {
        let length = Int(try stream.readUInt32())
        guard length <= Self.maximumMessageLength else { throw RFBError.corruptData("length \(length)") }
        return length
    }
}
