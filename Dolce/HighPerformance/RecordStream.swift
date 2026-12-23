import CryptoKit
import Foundation

/// The encrypted channel of Apple. Each record has a length, a body, padding and a checksum.
final class RecordStream: ByteReader, @unchecked Sendable {
    private static let blockSize = 16
    private static let lengthSize = 2
    private static let checksumSize = Insecure.SHA1.byteCount
    private static let maximumBody = 65_498

    private let stream: ByteStream
    private let decryptor: BlockCipher
    private var receivedRecords: UInt32 = 0
    private var storage = UnsafeMutableRawPointer.allocate(byteCount: 1 << 18, alignment: 16)
    private var capacity = 1 << 18
    private var head = 0
    private var tail = 0

    private let sendLock = NSLock()
    private let encryptor: BlockCipher
    private var sentRecords: UInt32 = 0

    init(stream: ByteStream, keys: RecordKeys) {
        self.stream = stream
        decryptor = BlockCipher(.decrypt, key: keys.key, mode: .chained(keys.initializationVector))
        encryptor = BlockCipher(.encrypt, key: keys.key, mode: .chained(keys.initializationVector))
    }

    deinit { storage.deallocate() }

    func read(_ count: Int) throws -> UnsafeRawBufferPointer {
        makeRoom(for: count)
        while tail - head < count { try receiveRecord() }
        defer { head += count }
        return UnsafeRawBufferPointer(start: storage + head, count: count)
    }

    func send(_ message: Data) {
        sendLock.withLock { stream.send(records(for: message)) }
    }

    /// Returns when the network accepts the message.
    func deliver(_ message: Data) async {
        await withCheckedContinuation { continuation in
            sendLock.withLock { stream.send(records(for: message)) { continuation.resume() } }
        }
    }

    private func records(for message: Data) -> Data {
        var rest = message
        var records = Data()
        while !rest.isEmpty {
            records.append(record(rest.prefix(Self.maximumBody)))
            rest = rest.dropFirst(Self.maximumBody)
        }
        return records
    }

    private func record(_ body: Data) -> Data {
        let unpadded = Self.lengthSize + body.count + Self.checksumSize
        let padding = (Self.blockSize - unpadded % Self.blockSize) % Self.blockSize
        var plain = Data()
        plain.append(bigEndian: UInt16(body.count))
        plain.append(body)
        plain.append(Data(count: padding))
        plain.append(contentsOf: Self.checksum(of: plain, record: sentRecords))
        sentRecords &+= 1
        var result = Data()
        result.append(bigEndian: UInt16(plain.count))
        result.append(contentsOf: encryptor.update(Array(plain)))
        return result
    }

    private func receiveRecord() throws {
        let length = Int(try stream.readUInt16())
        guard length >= Self.lengthSize + Self.checksumSize, length.isMultiple(of: Self.blockSize) else {
            throw RFBError.corruptData("record length \(length)")
        }
        let start = storage + tail
        decryptor.update(try stream.read(length), into: start)
        let covered = UnsafeRawBufferPointer(start: start, count: length - Self.checksumSize)
        let bodyLength = Int(covered.bigEndian(at: 0, as: UInt16.self))
        let sent = UnsafeRawBufferPointer(start: start + covered.count, count: Self.checksumSize)
        guard Self.checksum(of: covered, record: receivedRecords).elementsEqual(sent),
              Self.lengthSize + bodyLength <= covered.count
        else { throw RFBError.corruptData("record checksum") }
        receivedRecords &+= 1
        memmove(start, start + Self.lengthSize, bodyLength)
        tail += bodyLength
    }

    private static func checksum(of bytes: some DataProtocol, record: UInt32) -> Insecure.SHA1.Digest {
        var hash = Insecure.SHA1()
        withUnsafeBytes(of: record.bigEndian) { hash.update(bufferPointer: $0) }
        hash.update(data: bytes)
        return hash.finalize()
    }

    private func makeRoom(for count: Int) {
        let pending = tail - head
        let needed = max(count, pending) + Int(UInt16.max) + 1
        if needed > capacity {
            let grown = UnsafeMutableRawPointer.allocate(byteCount: needed, alignment: 16)
            grown.copyMemory(from: storage + head, byteCount: pending)
            storage.deallocate()
            storage = grown
            capacity = needed
        } else if head + needed > capacity {
            memmove(storage, storage + head, pending)
        } else {
            return
        }
        head = 0
        tail = pending
    }
}
