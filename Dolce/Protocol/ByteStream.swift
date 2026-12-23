import Foundation
import Network

/// The read functions block the thread. Only the protocol thread calls them.
final class ByteStream: ByteReader, @unchecked Sendable {
    private final class Mailbox: @unchecked Sendable {
        var data: Data?
        var error: NWError?
        let ready = DispatchSemaphore(value: 0)
    }

    private static let maximumReceive = 1 << 20

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "dolce.network", qos: .userInteractive)
    private var storage = UnsafeMutableRawPointer.allocate(byteCount: 1 << 21, alignment: 16)
    private var capacity = 1 << 21
    private var head = 0
    private var tail = 0

    init(endpoint: NWEndpoint) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 4
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.serviceClass = .interactiveVideo
        connection = NWConnection(to: endpoint, using: parameters)
    }

    deinit { storage.deallocate() }

    func open(timeout: TimeInterval) throws {
        let mailbox = Mailbox()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                mailbox.error = nil
                mailbox.ready.signal()
            case .failed(let error), .waiting(let error):
                mailbox.error = error
                if case .failed = state { mailbox.ready.signal() }
                if case .posix(.ECONNREFUSED) = error { mailbox.ready.signal() }
            case .cancelled:
                mailbox.error = .posix(.ECANCELED)
                mailbox.ready.signal()
            default:
                break
            }
        }
        connection.start(queue: queue)
        let result = mailbox.ready.wait(timeout: .now() + timeout)
        let error = queue.sync { mailbox.error }
        queue.async { [connection] in connection.stateUpdateHandler = nil }
        if case .posix(.ECONNREFUSED) = error {
            throw RFBError.unreachable(String(localized: "Turn on Screen Sharing in System Settings > General > Sharing."))
        }
        if error != nil {
            throw RFBError.unreachable(String(localized: "Make sure that the address is correct and that the Mac is on."))
        }
        if result == .timedOut { throw RFBError.timedOut }
    }

    func close() {
        connection.cancel()
    }

    var remoteHost: NWEndpoint.Host? {
        guard case .hostPort(let host, _) = connection.currentPath?.remoteEndpoint else { return nil }
        return host
    }

    func send(_ data: Data) {
        connection.send(content: data, completion: .contentProcessed { _ in })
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
        let needed = count + Self.maximumReceive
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
        let mailbox = Mailbox()
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maximumReceive) { data, _, _, error in
            mailbox.data = data
            mailbox.error = error
            mailbox.ready.signal()
        }
        mailbox.ready.wait()
        guard let data = mailbox.data, !data.isEmpty else { throw RFBError.disconnected }
        data.copyBytes(to: UnsafeMutableRawBufferPointer(start: storage + tail, count: data.count))
        tail += data.count
    }
}
