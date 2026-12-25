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
    private static let statisticsInterval = 1.0
    private static let shortestRepairWait = 0.15
    private static let longestRepairWait = 2.4
    private static let maximumSilence = 10.0
    private static let maximumStartDelay = 5.0

    private let videoSocket: MediaSocket
    private let soundSocket: MediaSocket
    private let video: MediaLeg
    private let sound: MediaLeg
    private let videoDecryptor: MediaDecryptor
    private let soundDecryptor: MediaDecryptor
    private let videoControl: ControlChannel
    private let soundControl: ControlChannel
    private let player: SoundPlayer?
    private let now: @Sendable () -> Double
    private let onStatistics: @Sendable (VideoStatistics) -> Void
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
    private var meter = VideoMeter()
    private var estimator = RateEstimator()
    private var lastRepairRequest = 0.0
    private var repairWait = shortestRepairWait
    private var lastVideoSignal = 0.0
    private var hasVideoSignal = false
    private var isShowing = true
    private var wasInForeground = true

    init(
        host: NWEndpoint.Host, soundPort: UInt16, videoPort: UInt16, offer: MediaOffer,
        player: SoundPlayer? = SoundPlayer(), now: @escaping @Sendable () -> Double,
        onStatistics: @escaping @Sendable (VideoStatistics) -> Void,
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
        self.player = player
        self.now = now
        self.onStatistics = onStatistics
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

    static let uptime: @Sendable () -> Double = { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    private func run() throws {
        let packet = UnsafeMutableRawBufferPointer.allocate(byteCount: Self.maximumPacket, alignment: 16)
        defer { packet.deallocate() }
        var (nextRateReport, nextAliveReport) = (0.0, 0.0)
        lastVideoSignal = now()
        var lastStatistics = lastVideoSignal

        while let (newSurface, decodeFailed) = takeRequests() {
            if let newSurface { restart(on: newSurface) }
            if decodeFailed { stream.waitForKeyFrame() }
            followApp()

            var descriptors = [videoSocket, soundSocket].map { pollfd(fd: $0.descriptor, events: Int16(POLLIN), revents: 0) }
            poll(&descriptors, 2, Self.pollMilliseconds)
            while let size = videoSocket.receive(into: packet) {
                try handleVideo(UnsafeMutableRawBufferPointer(rebasing: packet[..<size]))
                if now() >= nextRateReport { break }
            }
            while let size = soundSocket.receive(into: packet) {
                handleSound(UnsafeMutableRawBufferPointer(rebasing: packet[..<size]))
            }

            let time = now()
            if time >= nextRateReport {
                nextRateReport = time + Self.rateReportInterval
                if let report = monitor.report(from: video.source, at: time, availableKilobits: estimator.kilobits) { sendVideoControl(report) }
            }
            if time >= nextAliveReport {
                nextAliveReport = time + Self.aliveReportInterval
                sendVideoControl(ReceiverReport.alive(from: video.source))
                soundSocket.send(soundControl.protect(ReceiverReport.alive(from: sound.source)))
            }
            if time - lastStatistics >= Self.statisticsInterval {
                if var statistics = meter.take(addedDelay: monitor.delay, seconds: time - lastStatistics) {
                    estimator.update(with: statistics)
                    statistics.rateLimitInMegabits = estimator.kilobits / 1000
                    onStatistics(statistics)
                }
                lastStatistics = time
            }
            repairIfNeeded(at: time)
            let limit = hasVideoSignal ? Self.maximumSilence : Self.maximumStartDelay
            if time - lastVideoSignal > limit { throw RFBError.noVideo }
        }
    }

    /// The result is nil after a stop.
    private func takeRequests() -> (surface: VideoSurface?, hasDecodeFailure: Bool)? {
        lock.withLock {
            defer { (requestedSurface, hasDecodeFailure) = (nil, false) }
            return isStopped ? nil : (requestedSurface, hasDecodeFailure)
        }
    }

    private func restart(on surface: VideoSurface) {
        composer = FrameComposer(surface: surface, onFrame: onPicture)
        decoder = VideoDecoder()
        stream = StripStream()
        meter = VideoMeter()
        repairWait = Self.shortestRepairWait
        lastVideoSignal = now()
    }

    /// iOS destroys the decoder in the background. Thus, the video continues with a new decoder and a full picture.
    private func followApp() {
        let (isAllowed, isInForeground) = (GraphicsAccess.canDecode, GraphicsAccess.isAllowed)
        guard isAllowed != isShowing || isInForeground != wasInForeground else { return }
        isShowing = isAllowed
        wasInForeground = isInForeground
        if isAllowed {
            decoder = VideoDecoder()
            stream.waitForKeyFrame()
        } else {
            player?.pause()
        }
    }

    private func handleVideo(_ bytes: UnsafeMutableRawBufferPointer) throws {
        if ControlChannel.isControl(UnsafeRawBufferPointer(bytes)) {
            if videoControl.isAuthentic(UnsafeRawBufferPointer(bytes)) { videoArrived(at: now()) }
            return
        }
        guard let packet = videoDecryptor.decrypt(bytes), packet.payloadType == Self.videoPayload else { return }
        let time = now()
        videoArrived(at: time)
        meter.received(packet, bytes: bytes.count)
        let result = stream.add(packet)
        if let source = stream.source { monitor.received(packet, of: source, at: time) }
        switch result {
        case .incomplete:
            break
        case .lost(let ended):
            repairIfNeeded(at: time)
            // Without this report, the Mac sends the picture again at the full frame rate and fills the network.
            if let ended { acknowledge(ended) }
        case .picture(let picture):
            if picture.isKeyFrame { lastRepairRequest = time }
            if stream.isIntact { repairWait = Self.shortestRepairWait }
            try show(picture, arrival: time)
        }
    }

    private func videoArrived(at time: Double) {
        lastVideoSignal = time
        hasVideoSignal = true
    }

    private func show(_ picture: CodedPicture, arrival: Double) throws {
        guard let composer else { return }
        acknowledge(picture.order)
        guard isShowing, GraphicsAccess.canDecode else { return }
        let (strip, timestamp, codedSize) = (picture.strip, picture.timestamp, picture.codedSize)
        try decoder.decode(picture) { [weak self] image in
            if let image {
                composer.add(image, strip: strip, timestamp: timestamp, codedSize: codedSize, arrival: arrival)
            } else {
                self?.lock.withLock { self?.hasDecodeFailure = true }
            }
        }
    }

    private func repairIfNeeded(at time: Double) {
        guard composer != nil, !stream.isIntact, let source = stream.source,
              time - lastRepairRequest >= repairWait else { return }
        lastRepairRequest = time
        // A key frame needs more time on a slow network. A new request before it arrives starts it again.
        repairWait = min(repairWait * 2, Self.longestRepairWait)
        meter.keyFrameRequested()
        sendVideoControl(ReceiverReport.requestKeyFrame(of: source, from: video.source))
    }

    private func handleSound(_ bytes: UnsafeMutableRawBufferPointer) {
        guard isShowing, !ControlChannel.isControl(UnsafeRawBufferPointer(bytes)),
              let packet = soundDecryptor.decrypt(bytes), packet.payloadType == Self.soundPayload, !packet.payload.isEmpty
        else { return }
        player?.play(Data(packet.payload))
    }

    private func acknowledge(_ order: UInt16) {
        sendVideoControl(ReceiverReport.acknowledge(order, from: video.source))
    }

    private func sendVideoControl(_ report: Data) { videoSocket.send(videoControl.protect(report)) }
}
