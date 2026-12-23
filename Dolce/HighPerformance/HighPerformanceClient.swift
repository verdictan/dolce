import Foundation
import Network

/// The High Performance mode of Apple. The Mac moves its windows to a virtual display and sends that display as video.
/// Only the protocol thread uses the negotiation state.
final class HighPerformanceClient: RemoteClient, @unchecked Sendable {
    private enum Encoding: Int32, CaseIterable {
        // Because of the first entry, the Mac does not send pixels through this connection.
        case mediaStream = 1010
        case raw = 0
        case pointerPosition = 0x44C
        case displayInfo = 0x44D
        case key = 0x44F
        case pointerImage = 0x450
        case displayLayout = 0x451
        case vendorKeys = 0x453
        case keyboardSource = 0x455
        case desktopSize = -223
        case lastRectangle = -224
        case zrle = 16
    }

    private enum Phase {
        case creatingDisplay
        case ready
    }

    private static let connectTimeout: TimeInterval = 15
    private static let maximumPointerSide = 1024
    private static let maximumPointerBytes = 8 << 20
    private static let displayConfigurationMessage = 0x1D
    private static let onePixel = PixelRectangle(x: 0, y: 0, width: 1, height: 1)
    private static let idlePushInterval: UInt32 = 1_000_000
    private static let repeatedPortsWindow: Duration = .seconds(1)
    private static let deepPixelFormat: Data = {
        var format = ClientMessage.bgra32PixelFormat
        format[5] = 32
        return format
    }()

    private let stream: ByteStream
    private let credentials: Credentials
    private let target: VirtualDisplay
    private let refreshRate: Int
    private let timing: Timing
    private let uptime: @Sendable () -> Double
    private let onEvent: @Sendable (RFBEvent) -> Void
    private let offer = MediaOffer()
    private let lock = NSLock()
    private var records: RecordStream?
    private var receiver: MediaReceiver?
    private var hasEnded = false

    private var name = ""
    private var phase = Phase.creatingDisplay
    private var layout: DisplayLayout?
    private var ports: (sound: UInt16, video: UInt16)?
    private var isOfferOpen = false
    private var lastOffer: (display: VirtualDisplay, time: ContinuousClock.Instant)?
    private var pointerImages: [UInt32: CursorShape] = [:]
    private var shownSurface: VideoSurface?

    init(
        endpoint: NWEndpoint, credentials: Credentials, display: VirtualDisplay, refreshRate: Int, timing: Timing = .system,
        uptime: @escaping @Sendable () -> Double = MediaReceiver.uptime, onEvent: @escaping @Sendable (RFBEvent) -> Void
    ) {
        stream = ByteStream(endpoint: endpoint)
        self.credentials = credentials
        target = display
        self.refreshRate = refreshRate
        self.timing = timing
        self.uptime = uptime
        self.onEvent = onEvent
    }

    func start() {
        let thread = Thread { [self] in
            do {
                let records = try connect()
                let appleMessages = AppleMessageReader(reader: records, send: records.send, onEvent: onEvent)
                while true { try handleMessage(records, appleMessages) }
            } catch {
                end(error)
            }
        }
        thread.name = "dolce.protocol"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() {
        stream.close()
        lock.withLock {
            hasEnded = true
            return receiver
        }?.stop()
    }

    func send(_ message: Data) { lock.withLock { records }?.send(message) }

    func deliver(_ message: Data) async { await lock.withLock { records }?.deliver(message) }

    /// The virtual display already has the size of the device.
    func setPictureScale(_ scale: Double) {}

    func sendPointer(x: Int, y: Int, buttons: PointerButtons) {
        send(ClientMessage.pointer(x: x, y: y, buttons: buttons.inAppleOrder))
    }

    private func end(_ error: any Error) {
        let isFirst = lock.withLock {
            defer { hasEnded = true }
            return !hasEnded
        }
        stop()
        if isFirst { onEvent(.ended(error)) }
    }

    private func connect() throws -> RecordStream {
        try stream.open(timeout: Self.connectTimeout)
        let handshake = Handshake(stream: stream, credentials: credentials, dialect: .apple)
        guard let loginKey = try handshake.logIn() else { throw RFBError.highPerformanceUnsupported }
        let server = try handshake.openDesktop()
        try readCapabilities(server.name)

        stream.send(AppleMessage.viewerInfo)
        stream.send(AppleMessage.controlMode)
        stream.send(AppleMessage.watchPasteboard)
        stream.send(Data([0x12, 0, 0, 1, 0, 1, 0, 1, 0, 0, 0, 1]))
        stream.send(Data([0x12, 0, 0, 2, 0, 1, 0, 0]))
        let records = RecordStream(stream: stream, keys: try awaitKeys(loginKey))
        lock.withLock { self.records = records }

        createDisplay()
        send(ClientMessage.encodings(Encoding.allCases))
        rearm()
        return records
    }

    private func handleMessage(_ records: RecordStream, _ appleMessages: AppleMessageReader) throws {
        let message = try records.readUInt8()
        switch message {
        case 0: try handleUpdate(records)
        case 2: break
        case 3: try skipClipboard(records)
        case AppleMessage.miscellaneousStatus: try appleMessages.readStatus()
        case AppleMessage.pasteboard: try appleMessages.readPasteboard()
        case AppleMessage.drag: try appleMessages.skipDrag()
        case AppleMessage.fileCopy: try appleMessages.readFileCopy()
        default: throw RFBError.corruptData("message \(message)")
        }
    }

    private func skipClipboard(_ records: RecordStream) throws {
        try records.skip(3)
        try records.skip(Int(try records.readUInt32()))
    }

    /// The name field starts with flags. Then it has one bit for each message type that the Mac accepts.
    private func readCapabilities(_ field: [UInt8]) throws {
        let (bitmapStart, nameStart) = (6, 22)
        let message = Self.displayConfigurationMessage
        guard field.count >= nameStart, field[bitmapStart + message / 8] >> (7 - message % 8) & 1 == 1 else {
            throw RFBError.highPerformanceUnsupported
        }
        name = String(decoding: field[nameStart...], as: UTF8.self)
    }

    private func awaitKeys(_ loginKey: [UInt8]) throws -> RecordKeys {
        var message = try stream.readUInt8()
        while try message != 0 || !startsKeyUpdate() {
            switch message {
            case 0, 2:
                break
            case AppleMessage.miscellaneousStatus:
                _ = try stream.readUInt8()
                try stream.skip(Int(try stream.readUInt16()))
            default:
                throw RFBError.corruptData("message \(message)")
            }
            message = try stream.readUInt8()
        }
        try stream.skip(8)
        let encoding = try stream.readInt32()
        guard encoding == Encoding.key.rawValue else { throw RFBError.corruptData("encoding \(encoding)") }
        return RecordKeys(unwrapping: try stream.readBytes(RecordKeys.encodedLength), with: loginKey)
    }

    /// The Mac can send updates without rectangles before the keys.
    private func startsKeyUpdate() throws -> Bool {
        _ = try stream.readUInt8()
        return try stream.readUInt16() > 0
    }

    // MARK: Updates

    private func handleUpdate(_ records: RecordStream) throws {
        _ = try records.readUInt8()
        let rectangleCount = try records.readUInt16()
        rectangles: for _ in 0..<rectangleCount {
            let (x, y) = (Int(try records.readUInt16()), Int(try records.readUInt16()))
            let (width, height) = (Int(try records.readUInt16()), Int(try records.readUInt16()))
            let code = try records.readInt32()
            switch Encoding(rawValue: code) {
            case .mediaStream:
                try handleMediaReply(try MediaReply(try records.readBytes(Int(try records.readUInt16()))))
            case .displayLayout:
                try handleLayout(try DisplayLayout(try records.readBytes(Int(try records.readUInt16()))))
            case .pointerImage:
                try decodePointer(records, hotspot: (x, y), size: (width, height))
            case .pointerPosition:
                onEvent(.cursorPosition(x: x, y: y))
            case .vendorKeys, .keyboardSource:
                try records.skip(Int(try records.readUInt16()))
            case .displayInfo:
                try records.skip(8)
                try records.skip(Int(try records.readUInt16()) * 28)
            case .raw:
                try records.skip(width * height * 4)
            case .zrle:
                try records.skip(Int(try records.readUInt32()))
            case .desktopSize:
                break
            case .lastRectangle:
                break rectangles
            case .key, nil:
                throw RFBError.corruptData("encoding \(code)")
            }
        }
        send(ClientMessage.updateRequest(Self.onePixel, onlyChanges: true))
    }

    private func decodePointer(_ records: RecordStream, hotspot: (Int, Int), size: (Int, Int)) throws {
        let identifier = try records.readUInt32()
        let length = Int(try records.readUInt32())
        guard length <= Self.maximumPointerBytes else { throw RFBError.corruptData("pointer length \(length)") }
        let compressed = try records.read(length)
        if !compressed.isEmpty {
            let (width, height) = size
            guard width <= Self.maximumPointerSide, height <= Self.maximumPointerSide else {
                throw RFBError.corruptData("pointer size")
            }
            let count = width * height
            let planes = try Inflater.inflate(compressed, size: count * 5)
            let pixels = (0..<count).map { index in
                let alpha = UInt32(planes[count * 4 + index])
                return (0..<3).reduce(alpha << 24) { pixel, channel in
                    pixel | ((UInt32(planes[index * 4 + channel]) * alpha + 127) / 255) << (channel * 8)
                }
            }
            pointerImages[identifier] = CursorShape(
                width: width, height: height, hotspotX: hotspot.0, hotspotY: hotspot.1,
                desktopPixelsPerPixel: CGFloat(VirtualDisplay.density), premultipliedBGRA: pixels
            )
        }
        if let shape = pointerImages[identifier] { onEvent(.cursorShape(shape)) }
    }

    // MARK: Negotiation

    private func createDisplay() {
        phase = .creatingDisplay
        send(target.configurationMessage(refreshRate: refreshRate))
    }

    /// After each layout, the Mac stops the pointer updates until the viewer asks for them again.
    private func rearm() {
        send(AppleMessage.pushUpdates(of: Self.onePixel, everyMicroseconds: Self.idlePushInterval))
    }

    private func handleLayout(_ newLayout: DisplayLayout) throws {
        layout = newLayout
        send(Self.deepPixelFormat)
        rearm()
        send(AppleMessage.watchPasteboard)
        if !newLayout.isVirtual {
            // A login on the Mac moves the session back to the physical display.
            if phase == .ready { createDisplay() }
            return
        }
        phase = .ready
        try offerMedia()
    }

    private func handleMediaReply(_ reply: MediaReply) throws {
        switch reply {
        case .ports(let sound, let video):
            guard !isRepeat else { return }
            ports = (sound, video)
            try offerMedia()
        case .answer:
            guard isOfferOpen else { return }
            isOfferOpen = false
            send(ClientMessage.encodings(Encoding.allCases))
        case .failure(type: 1, _):
            throw RFBError.highPerformanceInUse
        case .failure(let type, let code):
            throw RFBError.videoRefused(type, code)
        case .unknown:
            break
        }
    }

    /// After a fast second connection, the Mac sends its ports two times. A second offer stops the new capture.
    private var isRepeat: Bool {
        guard let lastOffer, lastOffer.display == layout?.size else { return false }
        return isOfferOpen || timing.now() - lastOffer.time < Self.repeatedPortsWindow
    }

    /// The Mac accepts one offer each time it sends its ports.
    private func offerMedia() throws {
        guard let ports, let layout, !isOfferOpen, phase == .ready else { return }
        self.ports = nil
        isOfferOpen = true
        lastOffer = (layout.size, timing.now())
        let receiver = try mediaReceiver(ports)
        receiver.show(on: try VideoSurface(layout.size))
        send(try offer.message(for: layout.size))
    }

    private func mediaReceiver(_ ports: (sound: UInt16, video: UInt16)) throws -> MediaReceiver {
        if let receiver { return receiver }
        guard let host = stream.remoteHost else { throw RFBError.disconnected }
        let created = try MediaReceiver(
            host: host, soundPort: ports.sound, videoPort: ports.video, offer: offer, now: uptime,
            onPicture: { [weak self] in self?.pictureShown(on: $0) },
            onFailure: { [weak self] in self?.end($0) }
        )
        let isCurrent = lock.withLock {
            receiver = created
            return !hasEnded
        }
        guard isCurrent else { throw RFBError.disconnected }
        created.start()
        return created
    }

    private func pictureShown(on surface: VideoSurface) {
        let previous = lock.withLock {
            defer { shownSurface = surface }
            return shownSurface
        }
        if previous == nil {
            onEvent(.connected(name: name, surface))
        } else if previous !== surface {
            onEvent(.desktopReplaced(surface))
        }
        onEvent(.framePresented)
    }
}
