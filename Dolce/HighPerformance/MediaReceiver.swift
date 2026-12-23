import Foundation
import Network

/// Receives the video and the sound of the Mac through UDP. It has its own thread.
final class MediaReceiver: @unchecked Sendable {
    static let videoPayload: UInt8 = 100
    private static let soundPayload: UInt8 = 101
    private static let receiveBuffer: Int32 = 4 << 20
    private static let maximumPacket = 65_536
    private static let pollMilliseconds: Int32 = 10
    private static let rateReportInterval = 0.05
    private static let aliveReportInterval = 1.0
    private static let repairInterval = 0.15
    private static let maximumSilence = 10.0

    private let videoSocket: MediaSocket
    private let soundSocket: MediaSocket
    private let video: MediaLeg
    private let sound: MediaLeg
    private let videoDecryptor: MediaDecryptor
    private let soundDecryptor: MediaDecryptor
    private let videoControl: ControlChannel
    private let soundControl: ControlChannel
    private let player = SoundPlayer()
    private let onPicture: @Sendable (VideoSurface) -> Void
    private let onFailure: @Sendable (any Error) -> Void

    private let lock = NSLock()
    private var isStopped = false
    private var requestedSurface: VideoSurface?
    private var hasDecodeFailure = false

    private var composer: FrameComposer?
    private var decoder = VideoDecoder()
    private var stream = StripStream()
    private var monitor = RateMonitor()
    private var lastRepairRequest = 0.0
    private var lastVideoSignal = 0.0

    init(
        host: NWEndpoint.Host, soundPort: UInt16, videoPort: UInt16, offer: MediaOffer,
        onPicture: @escaping @Sendable (VideoSurface) -> Void, onFailure: @escaping @Sendable (any Error) -> Void
    ) throws {
        videoSocket = try MediaSocket(host: host, port: videoPort, receiveBuffer: Self.receiveBuffer)
        soundSocket = try MediaSocket(host: host, port: soundPort, receiveBuffer: Self.receiveBuffer)
        video = offer.video
        sound = offer.sound
        videoDecryptor = MediaDecryptor(masterKey: video.fromMac)
        soundDecryptor = MediaDecryptor(masterKey: sound.fromMac)
        videoControl = ControlChannel(video)
        soundControl = ControlChannel(sound)
        self.onPicture = onPicture
        self.onFailure = onFailure
    }

    func start() {
        let thread = Thread { [self] in
            do {
                try run()
            } catch {
                onFailure(error)
            }
            player?.stop()
        }
        thread.name = "dolce.media"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() { lock.withLock { isStopped = true } }

    func show(on surface: VideoSurface) { lock.withLock { requestedSurface = surface } }

    private static func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    private func run() throws {
        let packet = UnsafeMutableRawBufferPointer.allocate(byteCount: Self.maximumPacket, alignment: 16)
        defer { packet.deallocate() }
        var (nextRateReport, nextAliveReport) = (0.0, 0.0)
        lastVideoSignal = Self.now()

        while true {
            let (stopped, newSurface, decodeFailed) = lock.withLock {
                defer { (requestedSurface, hasDecodeFailure) = (nil, false) }
                return (isStopped, requestedSurface, hasDecodeFailure)
            }
            if stopped { return }
            if let newSurface { restart(on: newSurface) }
            if decodeFailed { stream.waitForKeyFrame() }

            var descriptors = [videoSocket, soundSocket].map { pollfd(fd: $0.descriptor, events: Int16(POLLIN), revents: 0) }
            poll(&descriptors, 2, Self.pollMilliseconds)
            while let size = videoSocket.receive(into: packet) {
                try handleVideo(UnsafeMutableRawBufferPointer(rebasing: packet[..<size]))
                if Self.now() >= nextRateReport { break }
            }
            while let size = soundSocket.receive(into: packet) {
                handleSound(UnsafeMutableRawBufferPointer(rebasing: packet[..<size]))
            }

            let time = Self.now()
            if time >= nextRateReport {
                nextRateReport = time + Self.rateReportInterval
                if let report = monitor.report(from: video.source, at: time) { sendVideoControl(report) }
            }
            if time >= nextAliveReport {
                nextAliveReport = time + Self.aliveReportInterval
                sendVideoControl(ReceiverReport.alive(from: video.source))
                soundSocket.send(soundControl.protect(ReceiverReport.alive(from: sound.source)))
            }
            repairIfNeeded(at: time)
            if time - lastVideoSignal > Self.maximumSilence { throw RFBError.noVideo }
        }
    }

    private func restart(on surface: VideoSurface) {
        composer = FrameComposer(surface: surface, onFrame: onPicture)
        decoder = VideoDecoder()
        stream = StripStream()
        lastVideoSignal = Self.now()
    }

    private func handleVideo(_ bytes: UnsafeMutableRawBufferPointer) throws {
        if ControlChannel.isControl(UnsafeRawBufferPointer(bytes)) {
            if videoControl.isAuthentic(UnsafeRawBufferPointer(bytes)) { lastVideoSignal = Self.now() }
            return
        }
        guard let packet = videoDecryptor.decrypt(bytes), packet.payloadType == Self.videoPayload else { return }
        let time = Self.now()
        lastVideoSignal = time
        let result = stream.add(packet)
        if let source = stream.source { monitor.received(packet, of: source, at: time) }
        switch result {
        case .incomplete:
            break
        case .lost:
            repairIfNeeded(at: time)
        case .picture(let picture):
            if picture.isKeyFrame { lastRepairRequest = time }
            try show(picture)
        }
    }

    private func show(_ picture: CodedPicture) throws {
        guard let composer else { return }
        sendVideoControl(ReceiverReport.acknowledge(picture.order, from: video.source))
        let (strip, timestamp, codedSize) = (picture.strip, picture.timestamp, picture.codedSize)
        try decoder.decode(picture) { [weak self] image in
            if let image {
                composer.add(image, strip: strip, timestamp: timestamp, codedSize: codedSize)
            } else {
                self?.lock.withLock { self?.hasDecodeFailure = true }
            }
        }
    }

    private func repairIfNeeded(at time: Double) {
        guard composer != nil, !stream.isIntact, let source = stream.source,
              time - lastRepairRequest >= Self.repairInterval else { return }
        lastRepairRequest = time
        sendVideoControl(ReceiverReport.requestKeyFrame(of: source, from: video.source))
    }

    private func handleSound(_ bytes: UnsafeMutableRawBufferPointer) {
        guard !ControlChannel.isControl(UnsafeRawBufferPointer(bytes)),
              let packet = soundDecryptor.decrypt(bytes), packet.payloadType == Self.soundPayload, !packet.payload.isEmpty
        else { return }
        player?.play(Data(packet.payload))
    }

    private func sendVideoControl(_ report: Data) { videoSocket.send(videoControl.protect(report)) }
}

/// The Mac sends from a port and to a port with the same number.
final class MediaSocket {
    let descriptor: Int32
    private var macAddress: sockaddr_in6

    init(host: NWEndpoint.Host, port: UInt16, receiveBuffer: Int32) throws {
        macAddress = try Self.address(of: host, port: port)
        descriptor = socket(AF_INET6, SOCK_DGRAM, 0)
        var (off, on, buffer) = (Int32(0), Int32(1), receiveBuffer)
        let size = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(descriptor, IPPROTO_IPV6, IPV6_V6ONLY, &off, size)
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &on, size)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVBUF, &buffer, size)
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        var local = sockaddr_in6()
        local.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        local.sin6_family = sa_family_t(AF_INET6)
        local.sin6_port = port.bigEndian
        let status = Self.withAddress(&local) { bind(descriptor, $0, $1) }
        guard status == 0 else {
            let reason = String(cString: strerror(errno))
            Darwin.close(descriptor)
            throw RFBError.unreachable("UDP port \(port): \(reason).")
        }
    }

    deinit { Darwin.close(descriptor) }

    func receive(into buffer: UnsafeMutableRawBufferPointer) -> Int? {
        let count = recv(descriptor, buffer.baseAddress, buffer.count, 0)
        return count > 0 ? count : nil
    }

    func send(_ packet: Data) {
        packet.withUnsafeBytes { bytes in
            _ = Self.withAddress(&macAddress) { sendto(descriptor, bytes.baseAddress, bytes.count, 0, $0, $1) }
        }
    }

    private static func withAddress<T>(_ address: inout sockaddr_in6, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
        }
    }

    private static func address(of host: NWEndpoint.Host, port: UInt16) throws -> sockaddr_in6 {
        let mappedPrefix = [UInt8](repeating: 0, count: 10) + [0xFF, 0xFF]
        var result = sockaddr_in6()
        result.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        result.sin6_family = sa_family_t(AF_INET6)
        result.sin6_port = port.bigEndian
        let bytes: [UInt8]
        switch host {
        case .ipv4(let address):
            bytes = mappedPrefix + address.rawValue
        case .ipv6(let address):
            bytes = Array(address.rawValue)
            result.sin6_scope_id = UInt32(address.interface?.index ?? 0)
        default:
            throw RFBError.unreachable("The network did not give an IP address.")
        }
        withUnsafeMutableBytes(of: &result.sin6_addr) { $0.copyBytes(from: bytes) }
        return result
    }
}
