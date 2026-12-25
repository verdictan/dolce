import Foundation
import Network

/// The read functions block the thread. Only the protocol thread calls them.
final class ByteStream: ByteReader, @unchecked Sendable {
    private static let growth = 1 << 20

    private let transport: any Transport
    private var storage = UnsafeMutableRawPointer.allocate(byteCount: 1 << 21, alignment: 16)
    private var capacity = 1 << 21
    private var head = 0
    private var tail = 0
    /// A Mac can accept the connection and then send nothing. After the first picture, silence is normal.
    var answerTimeout: TimeInterval?

    init(transport: any Transport, answerTimeout: TimeInterval? = nil) {
        self.transport = transport
        self.answerTimeout = answerTimeout
    }

    deinit { storage.deallocate() }

    func open(timeout: TimeInterval) throws { try transport.open(timeout: timeout) }
    func close() { transport.close() }

    var remoteHost: NWEndpoint.Host? { transport.remoteHost }
    var interface: NWInterface.InterfaceType? { transport.interface }

    func send(_ data: Data) { transport.send(data) {} }

    func send(_ data: Data, onAccepted: @escaping @Sendable () -> Void) { transport.send(data, onAccepted: onAccepted) }

    /// Returns when the network accepts the data. Thus, a large file does not fill the memory.
    func deliver(_ data: Data) async {
        await withCheckedContinuation { continuation in send(data) { continuation.resume() } }
    }

    func read(_ count: Int) throws -> UnsafeRawBufferPointer {
        makeRoom(for: count)
        while tail - head < count { try receive() }
        defer { head += count }
        return UnsafeRawBufferPointer(start: storage + head, count: count)
    }

    /// Gives the bytes that are available, and waits only if there are none. They stay valid until the next read.
    func readAvailable(atMost limit: Int) throws -> UnsafeRawBufferPointer {
        if head == tail {
            makeRoom(for: 0)
            try receive()
        }
        let count = min(limit, tail - head)
        defer { head += count }
        return UnsafeRawBufferPointer(start: storage + head, count: count)
    }

    private func makeRoom(for count: Int) {
        if head == tail { head = 0; tail = 0 }
        let needed = count + Self.growth
        guard head + needed > capacity else { return }
        let pending = tail - head
        if needed > capacity {
            let grownCapacity = max(needed, capacity * 2)
            let grown = UnsafeMutableRawPointer.allocate(byteCount: grownCapacity, alignment: 16)
            grown.copyMemory(from: storage + head, byteCount: pending)
            storage.deallocate()
            storage = grown
            capacity = grownCapacity
        } else {
            memmove(storage, storage + head, pending)
        }
        head = 0
        tail = pending
    }

    private func receive() throws {
        let data = try transport.receive(timeout: answerTimeout)
        makeRoom(for: tail - head + data.count)
        data.copyBytes(to: UnsafeMutableRawBufferPointer(start: storage + tail, count: data.count))
        tail += data.count
    }
}
