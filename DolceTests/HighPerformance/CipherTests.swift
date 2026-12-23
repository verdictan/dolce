import CryptoKit
import XCTest
@testable import Dolce

final class CipherTests: XCTestCase {
    /// The master key, the master salt and the derived keys are from RFC 6188, section 7.2.
    private let masterKey = hex("f0f04914b513f2763a1b1fa130f10e2998f6f6e43e4309d1e622a0e332b9f1b6 3b04803de51ee7c96423ab5b78d2")
    private let cipherKey = hex("5ba1064e30ec51613cad926c5a28ef731ec7fb397f70a960653caf06554cd8c4")
    private let salt = hex("fa31791685ca444a9e07c6c64e93")
    private let authenticationKey = hex("fd9c32d39ed5fbb5a9dc96b30818454d1313dc05")

    func testMediaKeysOfTheStandard() {
        let cipher = PacketCipher(masterKey: masterKey, purpose: .media)
        let message = text("packet").bytes
        func expectedTag(_ message: [UInt8]) -> [UInt8] {
            Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: authenticationKey)).prefix(10))
        }
        message.withUnsafeBytes {
            XCTAssertEqual(cipher.tag($0), expectedTag(message))
            XCTAssertEqual(cipher.tag($0, rollover: 0x01020304), expectedTag(message + [1, 2, 3, 4]))
        }

        let counter = (salt + [0, 0]).reduce(UInt128(0)) { $0 << 8 | UInt128($1) } ^ UInt128(0xAABBCCDD) << 64 ^ UInt128(7) << 16
        let blocks = [counter, counter + 1].flatMap { value in withUnsafeBytes(of: value.bigEndian) { Array($0) } }
        let expected = BlockCipher(.encrypt, key: cipherKey, mode: .separateBlocks).update(blocks)
        var bytes = [UInt8](repeating: 0, count: 32)
        bytes.withUnsafeMutableBytes { cipher.apply(to: $0, source: 0xAABBCCDD, index: 7) }
        XCTAssertEqual(bytes, expected)
        bytes.withUnsafeMutableBytes { cipher.apply(to: $0, source: 0xAABBCCDD, index: 7) }
        XCTAssertEqual(bytes, [UInt8](repeating: 0, count: 32))
        cipher.apply(to: UnsafeMutableRawBufferPointer(start: nil, count: 0), source: 1, index: 1)
    }

    /// The vector is from FIPS 197, appendix C.1.
    func testBlocks() {
        let key = hex("000102030405060708090a0b0c0d0e0f")
        let plain = hex("00112233445566778899aabbccddeeff")
        let coded = hex("69c4e0d86a7b0430d8cdb78070b4c55a")
        XCTAssertEqual(BlockCipher(.encrypt, key: key, mode: .separateBlocks).update(plain), coded)
        XCTAssertEqual(BlockCipher(.decrypt, key: key, mode: .separateBlocks).update(coded), plain)
    }

    func testChainedBlocksDependOnThePreviousBlock() {
        let key = [UInt8](repeating: 1, count: 16)
        let plain = [UInt8](repeating: 5, count: 32)
        let coded = BlockCipher(.encrypt, key: key, mode: .chained(key)).update(plain)
        XCTAssertNotEqual(coded[..<16], coded[16...])
        XCTAssertEqual(BlockCipher(.decrypt, key: key, mode: .chained(key)).update(coded), plain)
    }

    func testRecordKeys() {
        let login = [UInt8](repeating: 9, count: 16)
        let (key, vector) = ([UInt8](0..<16), [UInt8](16..<32))
        let message = [0, 0, 0, 1] + BlockCipher(.encrypt, key: login, mode: .separateBlocks).update(key + vector)
        XCTAssertEqual(message.count, RecordKeys.encodedLength)
        let keys = RecordKeys(unwrapping: message, with: login)
        XCTAssertEqual(keys.key, key)
        XCTAssertEqual(keys.initializationVector, vector)
    }

    func testControlChannel() {
        let leg = MediaLeg()
        let channel = ControlChannel(leg)
        let mac = PacketCipher(masterKey: leg.toMac, purpose: .control)
        let report = ReceiverReport.requestKeyFrame(of: 5, from: 6)
        for index in 0..<2 {
            let packet = channel.protect(report)
            XCTAssertEqual(packet.count, report.count + 4 + 10)
            XCTAssertEqual(packet.prefix(8), report.prefix(8))
            XCTAssertEqual(packet[12..<16], be32(0x8000_0000 | index))
            XCTAssertEqual(packet.suffix(10).bytes, packet.dropLast(10).withUnsafeBytes { mac.tag($0) })
            var body = Array(packet[8..<12])
            body.withUnsafeMutableBytes { mac.apply(to: $0, source: 6, index: UInt64(index)) }
            XCTAssertEqual(Data(body), report.suffix(4))
        }
    }

    func testControlAuthentication() {
        let leg = MediaLeg()
        let channel = ControlChannel(leg)
        let body = ReceiverReport.alive(from: 1) + be32(1)
        let tag = body.withUnsafeBytes { PacketCipher(masterKey: leg.fromMac, purpose: .control).tag($0) }
        func isAuthentic(_ packet: Data) -> Bool { packet.withUnsafeBytes { channel.isAuthentic($0) } }
        XCTAssertTrue(isAuthentic(body + tag))
        XCTAssertFalse(isAuthentic(body + tag.reversed()))
        XCTAssertFalse(isAuthentic(Data(count: 21)))
    }

    func testControlPacketTypes() {
        func isControl(_ type: UInt8, count: Int = 9) -> Bool {
            var packet = Data(count: count)
            packet[1] = type
            return packet.withUnsafeBytes { ControlChannel.isControl($0) }
        }
        XCTAssertEqual([199, 200, 207, 208].map { isControl($0) }, [false, true, true, false])
        XCTAssertFalse(isControl(200, count: 8))
    }
}

final class MediaDecryptorTests: XCTestCase {
    private let key = MediaLeg().fromMac
    private lazy var mac = MacMedia(masterKey: key, payloadType: 100)
    private lazy var decryptor = MediaDecryptor(masterKey: key)

    private func decrypt(_ data: Data) -> (packet: MediaPacket, payload: [UInt8])? {
        var data = data
        return data.withUnsafeMutableBytes { bytes in
            decryptor.decrypt(bytes).map { ($0, Array($0.payload)) }
        }
    }

    func testPacket() throws {
        let result = try XCTUnwrap(decrypt(mac.protect([1, 2, 3], sequence: 9, source: 77, timestamp: 1234)))
        XCTAssertEqual(result.payload, [1, 2, 3])
        XCTAssertEqual(result.packet.sequence, 9)
        XCTAssertEqual(result.packet.source, 77)
        XCTAssertEqual(result.packet.timestamp, 1234)
        XCTAssertEqual(result.packet.payloadType, 100)
        XCTAssertTrue(result.packet.endsPicture)
    }

    func testHeaderExtensions() {
        let oneSource = mac.protect([5], sequence: 1, source: 1, ends: false, first: 0x81, extra: be32(8))
        XCTAssertEqual(decrypt(oneSource)?.payload, [5])
        let oneWord = mac.protect([6], sequence: 2, source: 1, first: 0x90, extra: be16(0, 1) + be32(8))
        XCTAssertEqual(decrypt(oneWord)?.payload, [6])
    }

    func testDamagedPackets() {
        XCTAssertNil(decrypt(Data(count: 21)))
        XCTAssertNil(decrypt(mac.protect([1], sequence: 1, source: 1, first: 0x40)))
        XCTAssertNil(decrypt(mac.protect([1], sequence: 1, source: 1, first: 0x8F)))
        XCTAssertNil(decrypt(mac.protect([1], sequence: 1, source: 1, first: 0x90)))
        var changed = mac.protect([1], sequence: 1, source: 1)
        changed[12] ^= 1
        XCTAssertNil(decrypt(changed))
    }

    func testSequenceNumbers() {
        XCTAssertNotNil(decrypt(mac.protect([1], sequence: 65_535, source: 1)))
        XCTAssertNil(decrypt(mac.protect([1], sequence: 65_535, source: 1)), "duplicate")
        XCTAssertNil(decrypt(mac.protect([1], sequence: 65_534, source: 1)), "late")
        XCTAssertNotNil(decrypt(mac.protect([1], sequence: 0, source: 1, rollover: 1)))
        XCTAssertNotNil(decrypt(mac.protect([1], sequence: 3, source: 2)), "different source")
    }
}
