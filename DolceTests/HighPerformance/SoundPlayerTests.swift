import AVFoundation
import XCTest
@testable import Dolce

final class FakeSoundOutput: SoundOutput, @unchecked Sendable {
    var isRunning = false
    var startError: (any Error)?
    private(set) var starts = 0
    private(set) var stops = 0
    private(set) var buffers: [AVAudioPCMBuffer] = []
    private(set) var completions: [@Sendable () -> Void] = []

    func start() throws {
        starts += 1
        if let startError { throw startError }
        isRunning = true
    }

    func stop() { stops += 1 }

    func schedule(_ buffer: AVAudioPCMBuffer, completion: @escaping @Sendable () -> Void) {
        buffers.append(buffer)
        completions.append(completion)
    }
}

enum SoundFixture {
    /// AAC-ELD packets of a 440 Hz tone.
    static let packets: [Data] = {
        var description = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatMPEG4AAC_ELD, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: 480, mBytesPerFrame: 0, mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0
        )
        let coded = AVAudioFormat(streamDescription: &description)!
        let plain = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let converter = AVAudioConverter(from: plain, to: coded)!
        var time = 0
        return (0..<30).map { _ in
            let output = AVAudioCompressedBuffer(format: coded, packetCapacity: 1, maximumPacketSize: converter.maximumOutputPacketSize)
            converter.convert(to: output, error: nil) { frames, status in
                let input = AVAudioPCMBuffer(pcmFormat: plain, frameCapacity: frames)!
                input.frameLength = frames
                for frame in 0..<Int(frames) {
                    let sample = 0.5 * sin(Float(time) * 2 * .pi * 440 / 48_000)
                    for channel in 0..<2 { input.floatChannelData![channel][frame] = sample }
                    time += 1
                }
                status.pointee = .haveData
                return input
            }
            return Data(bytes: output.data, count: Int(output.byteLength))
        }
    }()
}

final class SoundPlayerTests: XCTestCase {
    private let output = FakeSoundOutput()
    private lazy var player = SoundPlayer { [output] _ in output }!

    private func play(_ packets: some Sequence<Data>) {
        packets.forEach(player.play)
        player.queue.sync {}
    }

    func testStartsAfterEightPackets() {
        play(SoundFixture.packets[..<7])
        XCTAssertEqual(output.buffers.count, 0)
        XCTAssertEqual(output.starts, 1)
        play(SoundFixture.packets[7..<9])
        XCTAssertEqual(output.buffers.count, 9)
        XCTAssertEqual(player.queuedPackets, 9)
        XCTAssertTrue(output.buffers.allSatisfy { $0.frameLength == 480 })
        let loudest = (0..<480).map { abs(output.buffers[8].floatChannelData![0][$0]) }.max()!
        XCTAssertEqual(loudest, 0.5, accuracy: 0.1)
    }

    func testLimitsTheDelay() {
        play(SoundFixture.packets)
        XCTAssertEqual(player.queuedPackets, 20)
        output.completions[0]()
        player.queue.sync {}
        XCTAssertEqual(player.queuedPackets, 19)
    }

    func testIgnoresDamagedPackets() {
        play(Array(repeating: Data([0xFF]), count: 8))
        XCTAssertEqual(output.buffers.count, 0)
    }

    func testStopAndFailure() {
        output.startError = RFBError.timedOut
        play(SoundFixture.packets)
        XCTAssertEqual(output.buffers.count, 0)
        XCTAssertEqual(output.starts, 1, "The next start is one second later")
        for _ in 0..<3 { play(SoundFixture.packets) }
        XCTAssertEqual(output.starts, 2)
        output.startError = nil
        player.stop()
        play(SoundFixture.packets)
        XCTAssertEqual(output.stops, 1)
        XCTAssertEqual(output.buffers.count, 0)
    }

    /// The engine renders to memory. Thus, the test does not need a speaker.
    func testEngine() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 480)
        let output = EngineOutput(format: format, engine: engine)
        XCTAssertFalse(output.isRunning)
        try output.start()
        XCTAssertTrue(output.isRunning)
        let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480)!
        sound.frameLength = 480
        for frame in 0..<480 { sound.floatChannelData![0][frame] = 0.25 }
        let played = Mail<Void>()
        output.schedule(sound) { played.post(()) }
        let rendered = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480)!
        var loudest: Float = 0
        try waitUntil {
            let status = try engine.renderOffline(480, to: rendered)
            XCTAssertEqual(status, .success)
            loudest = (0..<480).reduce(loudest) { max($0, rendered.floatChannelData![0][$1]) }
            return played.count == 1 && loudest > 0
        }
        XCTAssertEqual(loudest, 0.25, accuracy: 0.001)
        output.stop()
        XCTAssertFalse(output.isRunning)
    }

    func testDefaultOutput() { XCTAssertNotNil(SoundPlayer()) }
}
