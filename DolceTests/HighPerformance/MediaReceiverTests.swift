import Network
import XCTest
@testable import Dolce

final class MediaSocketTests: XCTestCase {
    func testBothAddressFamilies() throws {
        let peer = try MediaPeer()
        do {
            let socket = try MediaSocket(host: .ipv4(.loopback), port: peer.port, receiveBuffer: 65_536)
            socket.send(Data([1, 2]))
            XCTAssertEqual(try peer.receive(), Data([1, 2]))
        }
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 16, alignment: 1)
        defer { buffer.deallocate() }
        let own = try MediaSocket(host: .ipv6(.loopback), port: peer.port, receiveBuffer: 65_536)
        XCTAssertNil(own.receive(into: buffer))
        own.send(Data([3]))
        var poller = pollfd(fd: own.descriptor, events: Int16(POLLIN), revents: 0)
        XCTAssertEqual(poll(&poller, 1, 10_000), 1)
        XCTAssertEqual(own.receive(into: buffer), 1)
        XCTAssertEqual(buffer[0], 3)
    }

    func testTwoMacsUseTheSamePort() throws {
        let port = try MediaPeer().port
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 16, alignment: 1)
        defer { buffer.deallocate() }
        let first = try MediaSocket(host: .ipv4(.loopback), port: port, receiveBuffer: 65_536)
        let second = try MediaSocket(host: .ipv6(.loopback), port: port, receiveBuffer: 65_536)
        for (socket, other, value) in [(second, first, UInt8(3)), (first, second, UInt8(4))] {
            socket.send(Data([value]))
            var poller = pollfd(fd: socket.descriptor, events: Int16(POLLIN), revents: 0)
            XCTAssertEqual(poll(&poller, 1, 10_000), 1)
            XCTAssertEqual(socket.receive(into: buffer), 1)
            XCTAssertEqual(buffer[0], value)
            XCTAssertNil(other.receive(into: buffer))
        }
    }

    func testFailures() {
        assertThrows(.unreachable("The network did not give an IP address.")) {
            try MediaSocket(host: .name("mac.local", nil), port: 5900, receiveBuffer: 1)
        }
        let holder = socket(AF_INET6, SOCK_DGRAM, 0)
        defer { close(holder) }
        var address = sockaddr_in6()
        var size = socklen_t(MemoryLayout<sockaddr_in6>.size)
        address.sin6_family = sa_family_t(AF_INET6)
        withUnsafeMutablePointer(to: &address) {
            _ = $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(holder, $0, size) + getsockname(holder, $0, &size) }
        }
        let port = UInt16(bigEndian: address.sin6_port)
        assertThrows(.unreachable("UDP port \(port): Address already in use.")) {
            try MediaSocket(host: .ipv4(.loopback), port: port, receiveBuffer: 1)
        }
    }
}

final class MediaReceiverTests: XCTestCase {
    private let offer = MediaOffer()
    private let uptime = ManualUptime()
    private let output = FakeSoundOutput()
    private let pictures = Mail<VideoSurface>()
    private let failures = Mail<any Error>()
    private lazy var player = SoundPlayer { [output] _ in output }!
    private lazy var video = MacMedia(masterKey: offer.video.fromMac, payloadType: 100)
    private lazy var sound = MacMedia(masterKey: offer.sound.fromMac, payloadType: 101)
    private lazy var controlCipher = PacketCipher(masterKey: offer.video.toMac, purpose: .control)
    private var videoPeer: MediaPeer!
    private var soundPeer: MediaPeer!
    private var receiver: MediaReceiver!

    override func setUpWithError() throws {
        (videoPeer, soundPeer) = (try MediaPeer(), try MediaPeer())
        receiver = try MediaReceiver(
            host: .ipv4(.loopback), soundPort: soundPeer.port, videoPort: videoPeer.port, offer: offer, player: player,
            now: uptime.now, onStatistics: { _ in }, onPicture: pictures.post, onFailure: failures.post
        )
    }

    override func tearDown() {
        receiver.stop()
        receiver = nil
    }

    private func start() throws -> VideoSurface {
        let surface = try VideoSurface(VirtualDisplay(width: 128, height: 256))
        receiver.show(on: surface)
        receiver.start()
        XCTAssertEqual(try nextReport(), ReceiverReport.alive(from: offer.video.source))
        XCTAssertEqual(try soundPeer.receive().prefix(8), ReceiverReport.alive(from: offer.sound.source))
        return surface
    }

    /// Decrypts the next report about the video.
    private func nextReport() throws -> Data {
        let packet = try videoPeer.receive()
        let end = packet.count - 14
        let index = packet[end..<(end + 4)].bytes.bigEndian(at: 0, as: UInt32.self) & 0x7FFF_FFFF
        var body = packet[8..<end].bytes
        body.withUnsafeMutableBytes { controlCipher.apply(to: $0, source: offer.video.source, index: UInt64(index)) }
        return packet.prefix(8) + body
    }

    /// The rate reports depend on the time. Other reports do not.
    private func nextReport(after skipped: UInt32) throws -> Data {
        while true {
            let report = try nextReport()
            if report.count < 12 || report[8..<12].bytes.bigEndian(at: 0, as: UInt32.self) != skipped { return report }
        }
    }

    /// The receiver can ask for a key frame before all strips arrive. Thus, only the acknowledgements have a fixed sequence.
    private func waitForAcknowledgements() throws {
        for order in 0..<4 {
            let expected = ReceiverReport.acknowledge(UInt16(order), from: offer.video.source)
            var report = Data()
            while report.first != 0x80 || report.count != expected.count { report = try nextReport(after: rateReport) }
            XCTAssertEqual(report, expected)
        }
    }

    private let rateReport: UInt32 = 0x5243_544C

    func testAFrameShows() throws {
        let surface = try start()
        video.frame().forEach(videoPeer.send)
        try waitForAcknowledgements()
        XCTAssertTrue(try pictures.next() === surface)
        while pictures.count > 0 { _ = try pictures.next() }
        let pixels = readPixels(surface.texture)
        for (strip, level) in VideoFixture.levels.enumerated() {
            XCTAssertEqual(Double(pixels[(strip * 64 + 32) * 128 + 64] & 0xFF), Double(level), accuracy: 4)
        }
    }

    func testRateReport() throws {
        _ = try start()
        videoPeer.send(video.packet(singleUnit([2, 1, 0, 0], order: 0), timestamp: 0x0100))
        XCTAssertEqual(
            try nextReport(), ReceiverReport.requestKeyFrame(of: video.source, from: offer.video.source)
        )
        XCTAssertEqual(try nextReport(), ReceiverReport.acknowledge(0, from: offer.video.source))
        uptime.advance(0.06)
        let report = try nextReport()
        XCTAssertEqual(report[8..<12], be32(Int(rateReport)))
        XCTAssertEqual(report.count, 32)
    }

    func testALossAsksForAKeyFrame() throws {
        _ = try start()
        let request = ReceiverReport.requestKeyFrame(of: video.source, from: offer.video.source)
        video.frame().forEach(videoPeer.send)
        try waitForAcknowledgements()
        _ = try pictures.next()
        video.skipPacket()
        videoPeer.send(video.packet(singleUnit([2, 1, 0, 0], order: 4)))
        XCTAssertEqual(try nextReport(after: rateReport), ReceiverReport.acknowledge(4, from: offer.video.source))
        uptime.advance(0.2)
        XCTAssertEqual(try nextReport(after: rateReport), request)
    }

    func testAnUndecodablePictureAsksForAKeyFrame() throws {
        _ = try start()
        videoPeer.send(video.packet(singleUnit(VideoFixture.images[0], order: 0)))
        XCTAssertEqual(try nextReport(after: rateReport), ReceiverReport.acknowledge(0, from: offer.video.source))
        uptime.advance(0.2)
        XCTAssertEqual(
            try nextReport(after: rateReport), ReceiverReport.requestKeyFrame(of: video.source, from: offer.video.source)
        )
    }

    func testPicturesBeforeTheSurfaceAreIgnored() throws {
        receiver.start()
        _ = try nextReport()
        video.frame().forEach(videoPeer.send)
        uptime.advance(1.1)
        XCTAssertEqual(try nextReport(after: rateReport), ReceiverReport.alive(from: offer.video.source))
        XCTAssertEqual(pictures.count, 0)
    }

    func testSilenceStopsTheVideo() throws {
        _ = try start()
        uptime.advance(10.1)
        guard case RFBError.noVideo = try failures.next() else { return XCTFail("Wrong error") }
    }

    func testControlPacketsBreakTheSilence() throws {
        _ = try start()
        uptime.advance(4)
        _ = try nextReport(after: rateReport)
        let body = ReceiverReport.alive(from: 1) + be32(0)
        let macControl = PacketCipher(masterKey: offer.video.fromMac, purpose: .control)
        videoPeer.send(body + Data(count: 10))
        videoPeer.send(body + body.withUnsafeBytes { macControl.tag($0) })
        // This picture gets no report until the receiver has read the control packets before it.
        videoPeer.send(video.packet(singleUnit(VideoFixture.images[0], order: 0)))
        XCTAssertEqual(try nextReport(after: rateReport), ReceiverReport.acknowledge(0, from: offer.video.source))
        uptime.advance(6)
        _ = try nextReport(after: rateReport)
        XCTAssertEqual(failures.count, 0)
    }

    func testSound() throws {
        _ = try start()
        soundPeer.send(ReceiverReport.alive(from: 1) + Data(count: 20))
        soundPeer.send(sound.packet([]))
        for packet in SoundFixture.packets.prefix(8) { soundPeer.send(sound.packet(packet.bytes)) }
        waitUntil { self.player.queue.sync { self.player.queuedPackets == 8 } }
        receiver.stop()
        waitUntil { self.player.queue.sync { self.output.stops == 1 } }
    }

    func testUptimeMoves() {
        let start = MediaReceiver.uptime()
        XCTAssertGreaterThanOrEqual(MediaReceiver.uptime(), start)
    }
}
