import Network
import XCTest
@testable import Dolce

final class ByteStreamTests: XCTestCase {
    func testNumbers() throws {
        let (stream, peer) = try openStream()
        peer.send(Data([1, 2, 3, 4, 5, 6, 7, 0xFF, 0xFF, 0xFF, 0xFE]))
        XCTAssertEqual(try stream.readUInt8(), 1)
        XCTAssertEqual(try stream.readUInt16(), 0x0203)
        XCTAssertEqual(try stream.readUInt32(), 0x04050607)
        XCTAssertEqual(try stream.readInt32(), -2)
    }

    func testReadAvailableNeverWaitsForMore() throws {
        let (stream, peer) = try openStream()
        peer.send(Data([1, 2, 3]))
        XCTAssertEqual(try stream.readUInt8(), 1)
        XCTAssertEqual(try stream.readAvailable(atMost: 1).first, 2)
        XCTAssertEqual(try stream.readAvailable(atMost: 10).first, 3)
        peer.send(Data([4]))
        XCTAssertEqual(Array(try stream.readAvailable(atMost: 10)), [4])
    }

    func testLargeDataKeepsItsSequence() throws {
        let (stream, peer) = try openStream()
        let data = Data((0..<8_000_000).map { UInt8(truncatingIfNeeded: $0 ^ $0 >> 8) })
        peer.send(data)
        var offset = 0
        for size in Array(repeating: 300_001, count: 12) + [4_000_000] {
            let isEqual = try stream.read(size).elementsEqual(data[offset..<(offset + size)])
            XCTAssertTrue(isEqual, "offset \(offset)")
            offset += size
        }
    }

    func testSendAndClose() throws {
        let (stream, peer) = try openStream()
        XCTAssertEqual(stream.remoteHost, "127.0.0.1")
        stream.send(text("hello"))
        XCTAssertEqual(try peer.read(5), text("hello"))
        peer.close()
        assertThrows(.disconnected) { try stream.readUInt8() }
        stream.close()
    }

    func testNoRemoteHostBeforeTheConnection() {
        XCTAssertNil(ByteStream(endpoint: .hostPort(host: "127.0.0.1", port: 1)).remoteHost)
    }

    func testRefusedConnection() throws {
        let port = try LoopbackServer().port
        let stream = ByteStream(endpoint: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!))
        XCTAssertThrowsError(try stream.open(timeout: 10)) {
            XCTAssertTrue($0.localizedDescription.contains("Turn on Screen Sharing"), $0.localizedDescription)
        }
    }

    func testConnectionStates() {
        let error = NWError.posix(.EHOSTUNREACH)
        let expected: [(NWConnection.State, NWError?, DispatchTimeoutResult)] = [
            (.setup, nil, .timedOut), (.preparing, nil, .timedOut), (.ready, nil, .success),
            (.waiting(error), error, .timedOut), (.waiting(.posix(.ECONNREFUSED)), .posix(.ECONNREFUSED), .success),
            (.failed(error), error, .success), (.cancelled, .posix(.ECANCELED), .success),
        ]
        for (state, error, result) in expected {
            let mailbox = ByteStream.Mailbox()
            mailbox.record(state)
            XCTAssertEqual(mailbox.error, error, "\(state)")
            XCTAssertEqual(mailbox.ready.wait(timeout: .now()), result, "\(state)")
        }
    }

    func testFailures() {
        func describe(_ error: NWError?, _ result: DispatchTimeoutResult) -> String {
            String(describing: ByteStream.failure(error, result))
        }
        XCTAssertEqual(describe(nil, .success), "nil")
        XCTAssertTrue(describe(nil, .timedOut).contains("timedOut"))
        XCTAssertTrue(describe(.posix(.EHOSTUNREACH), .timedOut).contains("the address is correct"))
        XCTAssertTrue(describe(.posix(.ECONNREFUSED), .success).contains("Turn on Screen Sharing"))
    }

    func testOnlyALostNetworkIsANetworkLoss() {
        for code in [POSIXErrorCode.ETIMEDOUT, .ENETDOWN, .ENETUNREACH, .EHOSTUNREACH] {
            XCTAssertTrue(ByteStream.isNetworkLoss(.posix(code)))
        }
        XCTAssertFalse(ByteStream.isNetworkLoss(.posix(.ECONNRESET)))
        XCTAssertFalse(ByteStream.isNetworkLoss(nil))
    }
}
