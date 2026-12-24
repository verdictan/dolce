import XCTest
@testable import Dolce

/// Use the Release configuration for these tests. The Debug configuration is many times slower.
final class Benchmarks: XCTestCase {
    private static let masterKey = [UInt8](0..<46)
    private static let packetBody = 1200
    private static let packetsPerPicture = 25
    private static let frames = 60

    /// The video of one second: 60 frames of 4 strips, 7 MB.
    private func encryptedVideo() -> [Data] {
        let mac = MacMedia(masterKey: Self.masterKey, payloadType: 100)
        var packets: [Data] = []
        for frame in 0..<Self.frames {
            for strip in 0..<StripStream.stripCount {
                let order = UInt16(frame * StripStream.stripCount + strip)
                let unitKind: UInt8 = frame == 0 && strip == 0 ? 19 : 1
                for part in 0..<Self.packetsPerPicture {
                    let isLast = part == Self.packetsPerPicture - 1
                    let header: [UInt8] = [
                        49 << 1, 1, (part == 0 ? 0x80 : 0) | (isLast ? 0x40 : 0) | unitKind,
                        UInt8(order >> 8), UInt8(order & 0xFF),
                    ]
                    let body = [UInt8](repeating: UInt8(truncatingIfNeeded: part), count: Self.packetBody)
                    packets.append(mac.packet(header + body, strip: UInt32(strip), timestamp: UInt32(frame), ends: isLast))
                }
            }
        }
        return packets
    }

    func testPacketsToPictures() {
        let packets = encryptedVideo()
        let memory = UnsafeMutableRawBufferPointer.allocate(byteCount: 2048, alignment: 16)
        defer { memory.deallocate() }
        measure(metrics: [XCTClockMetric()]) {
            let decryptor = MediaDecryptor(masterKey: Self.masterKey)
            var stream = StripStream()
            var (pictures, bytes) = (0, 0)
            for packet in packets {
                packet.copyBytes(to: memory)
                guard let media = decryptor.decrypt(UnsafeMutableRawBufferPointer(rebasing: memory[..<packet.count])) else { continue }
                if case .picture(let picture) = stream.add(media) {
                    pictures += 1
                    bytes += picture.codedSize
                }
            }
            XCTAssertEqual(pictures, Self.frames * StripStream.stripCount)
            XCTAssertEqual(bytes, pictures * (Self.packetsPerPicture * Self.packetBody + 2))
        }
    }

    /// A full 2560 x 1600 picture in Standard mode. One half has raw tiles, and the other half has 16 colors.
    func testStandardPicture() throws {
        let (width, height, tile) = (2560, 1600, 64)
        var bytes: [UInt8] = []
        for row in 0..<(height / tile) {
            for column in 0..<(width / tile) {
                if (row + column).isMultiple(of: 2) {
                    bytes.append(0)
                    bytes.append(contentsOf: (0..<(tile * tile * 3)).map { UInt8(truncatingIfNeeded: $0 &* 31) })
                } else {
                    bytes.append(16)
                    bytes.append(contentsOf: (0..<48).map { UInt8($0 * 5) })
                    bytes.append(contentsOf: (0..<(tile * tile / 2)).map { UInt8(truncatingIfNeeded: $0 &* 17) })
                }
            }
        }
        let store = try FrameStore(width: width, height: height)
        var (decoding, showing) = ([Double](), [Double]())
        for _ in 0..<20 {
            let start = Profiling.uptime
            bytes.withUnsafeBytes { try! ZRLEDecoder.decode($0, into: store, rectangle: store.bounds) }
            let decoded = Profiling.uptime
            store.markChanged(store.bounds)
            XCTAssertTrue(store.presentChanges())
            decoding.append(decoded - start)
            showing.append(Profiling.uptime - decoded)
        }
        print("BENCHMARK standard picture: decode \(String(format: "%.2f", decoding.sorted()[10] * 1000)) ms, show \(String(format: "%.2f", showing.sorted()[10] * 1000)) ms")
        measure(metrics: [XCTClockMetric()]) {
            bytes.withUnsafeBytes { try! ZRLEDecoder.decode($0, into: store, rectangle: store.bounds) }
            store.markChanged(store.bounds)
            XCTAssertTrue(store.presentChanges())
        }
    }

    /// The time that VideoToolbox uses for one strip.
    func testDecoderDelay() throws {
        let decoder = VideoDecoder()
        let images = Mail<Bool>()
        var delays: [Double] = []
        for _ in 0..<200 {
            let start = Profiling.uptime
            try decoder.decode(VideoFixture.picture(0)) { images.post($0 != nil) }
            XCTAssertTrue(try images.next())
            delays.append(Profiling.uptime - start)
            usleep(8000)
        }
        let median = delays.sorted()[100] * 1000
        print("BENCHMARK decoder alone: median \(String(format: "%.2f", median)) ms")
    }

    /// The time from the last packet of a frame to the picture, through the receiver, the decoder and the composer.
    func testPictureDelay() throws {
        let offer = MediaOffer()
        let pictures = Mail<VideoSurface>()
        let (videoPeer, soundPeer) = (try MediaPeer(), try MediaPeer())
        let receiver = try MediaReceiver(
            host: .ipv4(.loopback), soundPort: soundPeer.port, videoPort: videoPeer.port, offer: offer, player: nil,
            now: MediaReceiver.uptime, onStatistics: { _ in }, onPicture: pictures.post, onFailure: { _ in }
        )
        defer { receiver.stop() }
        receiver.show(on: try VideoSurface(VirtualDisplay(width: 128, height: 256)))
        receiver.start()
        let video = MacMedia(masterKey: offer.video.fromMac, payloadType: 100)

        var shownParts = 0
        func delay(of packets: [Data]) throws -> Double {
            usleep(8000)
            while pictures.count > 0 {
                _ = try pictures.next()
                shownParts += 1
            }
            packets.forEach(videoPeer.send)
            let sent = Profiling.uptime
            _ = try pictures.next()
            shownParts += 1
            return Profiling.uptime - sent
        }
        func report(_ name: String, _ delays: [Double]) {
            let sorted = delays.sorted()
            let (median, worst) = (sorted[sorted.count / 2] * 1000, sorted[sorted.count * 95 / 100] * 1000)
            print("BENCHMARK \(name): median \(String(format: "%.2f", median)) ms, 95% \(String(format: "%.2f", worst)) ms")
        }

        var full: [Double] = []
        for _ in 0..<200 {
            full.append(try delay(of: video.frame()))
        }
        report("full frame", full)
        usleep(8000)
        shownParts += pictures.count
        print("BENCHMARK parts shown for each full frame: \(String(format: "%.2f", Double(shownParts) / 200))")

        var order = UInt16(200 * StripStream.stripCount)
        var partial: [Double] = []
        for index in 0..<200 {
            let units = VideoFixture.picture(0).units
            let packets = units.enumerated().map { position, unit in
                video.packet(singleUnit(unit, order: order), timestamp: UInt32(1_000_000 + index), ends: position == units.count - 1)
            }
            order += 1
            partial.append(try delay(of: packets))
        }
        report("one strip", partial)
    }
}
