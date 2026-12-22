import Foundation
import Network

/// Apple's High Performance mode. The Mac moves its windows to a virtual display and sends that display as video.
/// Negotiation state belongs to the protocol thread.
final class HighPerformanceClient: RemoteClient, @unchecked Sendable {
    private enum Encoding: Int32, CaseIterable {
        // The first entry stops the Mac from sending pixels on this connection.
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
        case resizingDisplay
        case ready
    }

    private static let connectTimeout: TimeInterval = 15
    private static let maximumPointerSide = 1024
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
        endpoint: NWEndpoint, credentials: Credentials, display: VirtualDisplay,
        onEvent: @escaping @Sendable (RFBEvent) -> Void
    ) {
        stream = ByteStream(endpoint: endpoint)
        self.credentials = credentials
        target = display
        self.onEvent = onEvent
    }

    func start() {
        let thread = Thread { [self] in
            do {
                try run()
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

    private func run() throws {
        try stream.open(timeout: Self.connectTimeout)
        let handshake = Handshake(stream: stream, credentials: credentials, dialect: .apple)
        guard let loginKey = try handshake.logIn() else { throw RFBError.usernameRequired }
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

        let appleMessages = AppleMessageReader(reader: records, send: records.send, onEvent: onEvent)
        while true {
            let message = try records.readUInt8()
            switch message {
            case 0: try handleUpdate(records)
            case 2: break
            case 3:
                try records.skip(3)
                try records.skip(Int(try records.readUInt32()))
            case AppleMessage.miscellaneousStatus: try appleMessages.readStatus()
            case AppleMessage.pasteboard: try appleMessages.readPasteboard()
            case AppleMessage.drag: try appleMessages.skipDrag()
            default: throw RFBError.corruptData("message \(message)")
            }
        }
    }

    /// The name field starts with flags and one bit for each message type that the Mac accepts.
    private func readCapabilities(_ field: [UInt8]) throws {
        let (bitmapStart, nameStart) = (6, 22)
        let message = Self.displayConfigurationMessage
        guard field.count >= nameStart, field[bitmapStart + message / 8] >> (7 - message % 8) & 1 == 1 else {
            throw RFBError.highPerformanceUnsupported
        }
        name = String(decoding: field[nameStart...], as: UTF8.self)
    }

    private func awaitKeys(_ loginKey: [UInt8]) throws -> RecordKeys {
        while true {
            let message = try stream.readUInt8()
            switch message {
            case 0:
                _ = try stream.readUInt8()
                guard try stream.readUInt16() > 0 else { continue }
                try stream.skip(8)
                let encoding = try stream.readInt32()
                guard encoding == Encoding.key.rawValue else { throw RFBError.corruptData("encoding \(encoding)") }
                return RecordKeys(unwrapping: try stream.readBytes(RecordKeys.encodedLength), with: loginKey)
            case 2:
                break
            case AppleMessage.miscellaneousStatus:
                _ = try stream.readUInt8()
                try stream.skip(Int(try stream.readUInt16()))
            default:
                throw RFBError.corruptData("message \(message)")
            }
        }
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
        let compressed = try records.read(Int(try records.readUInt32()))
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
                    pixel | (UInt32(planes[index * 4 + channel]) * alpha + 127) / 255 << (channel * 8)
                }
            }
            pointerImages[identifier] = CursorShape(
                width: width, height: height, hotspotX: hotspot.0, hotspotY: hotspot.1,
                desktopPixelsPerPixel: VirtualDisplay.density, premultipliedBGRA: pixels
            )
        }
        if let shape = pointerImages[identifier] { onEvent(.cursorShape(shape)) }
    }

    // MARK: Negotiation

    private func createDisplay() {
        phase = .creatingDisplay
        send(VirtualDisplay.initial.configurationMessage(followsViewer: false))
    }

    /// The Mac stops the pointer updates after each layout until the viewer asks again.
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
            if phase != .creatingDisplay { createDisplay() }
            return
        }
        if phase == .resizingDisplay, newLayout.size == target || newLayout.size != .initial { phase = .ready }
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
            if phase == .creatingDisplay {
                phase = .resizingDisplay
                ports = nil
                rearm()
                send(target.configurationMessage(followsViewer: true))
            }
        case .failure(type: 1, _):
            throw RFBError.highPerformanceInUse
        case .failure(let type, let code):
            throw RFBError.videoRefused(type, code)
        case .unknown:
            break
        }
    }

    /// After a quick reconnect the Mac names its ports twice. A second offer would stop the capture that just starts.
    private var isRepeat: Bool {
        guard let lastOffer, lastOffer.display == layout?.size else { return false }
        return isOfferOpen || ContinuousClock.now - lastOffer.time < Self.repeatedPortsWindow
    }

    /// The Mac takes one offer each time it names its ports.
    private func offerMedia() throws {
        guard let ports, let layout, layout.isVirtual, !isOfferOpen, phase != .resizingDisplay else { return }
        self.ports = nil
        isOfferOpen = true
        lastOffer = (layout.size, .now)
        let receiver = try mediaReceiver(ports)
        if phase == .ready { receiver.show(on: try VideoSurface(layout.size)) }
        send(try offer.message(for: layout.size))
    }

    private func mediaReceiver(_ ports: (sound: UInt16, video: UInt16)) throws -> MediaReceiver {
        if let receiver { return receiver }
        guard let host = stream.remoteHost else { throw RFBError.disconnected }
        let created = try MediaReceiver(
            host: host, soundPort: ports.sound, videoPort: ports.video, offer: offer,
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
