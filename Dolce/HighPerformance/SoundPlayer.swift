import AVFoundation

/// Plays the sound of the Mac. During a High Performance session, the speakers of the Mac are silent.
final class SoundPlayer: @unchecked Sendable {
    private static let framesPerPacket: AVAudioFrameCount = 480
    private static let packetsBeforeStart = 8
    private static let maximumQueuedPackets = 20
    /// During a phone call, iOS refuses each start. One second has 100 packets.
    private static let packetsBeforeRetry = 100

    let queue = DispatchQueue(label: "dolce.sound", qos: .userInteractive)
    private let output: any SoundOutput
    private let format: AVAudioFormat
    private let input: AVAudioFormat
    private let converter: AVAudioConverter
    private var waiting: [AVAudioPCMBuffer] = []
    private(set) var queuedPackets = 0
    private var isStopped = false
    private var packetsUntilStart = 0

    init?(makeOutput: (AVAudioFormat) -> any SoundOutput = { EngineOutput(format: $0) }) {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        var description = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatMPEG4AAC_ELD, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: Self.framesPerPacket, mBytesPerFrame: 0, mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0
        )
        guard let input = AVAudioFormat(streamDescription: &description),
              let converter = AVAudioConverter(from: input, to: format) else { return nil }
        self.input = input
        self.converter = converter
        self.format = format
        output = makeOutput(format)
    }

    func play(_ packet: Data) {
        queue.async { [self] in
            guard !isStopped, startEngine(), queuedPackets < Self.maximumQueuedPackets, let sound = decode(packet) else { return }
            waiting.append(sound)
            guard queuedPackets > 0 || waiting.count >= Self.packetsBeforeStart else { return }
            for buffer in waiting {
                queuedPackets += 1
                output.schedule(buffer) { [weak self] in
                    guard let self else { return }
                    queue.async { self.queuedPackets -= 1 }
                }
            }
            waiting = []
        }
    }

    /// The next packet starts the sound again.
    func pause() {
        queue.async { [self] in
            waiting = []
            output.stop()
        }
    }

    func stop() {
        queue.async { [self] in
            isStopped = true
            output.stop()
        }
    }

    private func startEngine() -> Bool {
        if output.isRunning { return true }
        guard packetsUntilStart == 0 else {
            packetsUntilStart -= 1
            return false
        }
        do {
            try output.start()
            return true
        } catch {
            packetsUntilStart = Self.packetsBeforeRetry
            return false
        }
    }

    private func decode(_ packet: Data) -> AVAudioPCMBuffer? {
        let compressed = AVAudioCompressedBuffer(format: input, packetCapacity: 1, maximumPacketSize: packet.count)
        packet.copyBytes(to: compressed.data.assumingMemoryBound(to: UInt8.self), count: packet.count)
        compressed.byteLength = UInt32(packet.count)
        compressed.packetCount = 1
        compressed.packetDescriptions?.pointee = AudioStreamPacketDescription(
            mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(packet.count)
        )
        guard let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: Self.framesPerPacket) else { return nil }
        var isTaken = false
        let status = converter.convert(to: sound, error: nil) { _, inputStatus in
            inputStatus.pointee = isTaken ? .noDataNow : .haveData
            defer { isTaken = true }
            return isTaken ? nil : compressed
        }
        return status == .error || sound.frameLength == 0 ? nil : sound
    }
}
