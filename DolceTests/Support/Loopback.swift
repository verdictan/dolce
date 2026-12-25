import Foundation
import Network
import XCTest
@testable import Dolce

struct SocketFailure: Error { let code = errno }

/// A TCP server on 127.0.0.1. The kernel accepts connections before the test calls `accept`.
final class LoopbackServer {
    private let descriptor: Int32
    let port: UInt16

    var endpoint: NWEndpoint { .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!) }

    init() throws {
        descriptor = socket(AF_INET, SOCK_STREAM, 0)
        port = try bindToLoopback(descriptor)
        guard listen(descriptor, 4) == 0 else { throw SocketFailure() }
    }

    deinit { close(descriptor) }

    func accept() throws -> LoopbackPeer {
        var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        guard poll(&poller, 1, 10_000) == 1 else { throw SocketFailure() }
        let accepted = Darwin.accept(descriptor, nil, nil)
        guard accepted >= 0 else { throw SocketFailure() }
        return LoopbackPeer(accepted)
    }
}

final class LoopbackPeer: @unchecked Sendable {
    private let descriptor: Int32
    private let sendQueue = DispatchQueue(label: "dolce.tests.peer")
    private var isClosed = false

    init(_ descriptor: Int32) {
        self.descriptor = descriptor
        var (timeout, on) = (timeval(tv_sec: 10, tv_usec: 0), Int32(1))
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
    }

    deinit { if !isClosed { Darwin.close(descriptor) } }

    func send(_ data: Data) {
        sendQueue.async { [descriptor] in
            var rest = data[...]
            while !rest.isEmpty {
                let count = rest.withUnsafeBytes { Darwin.send(descriptor, $0.baseAddress, $0.count, 0) }
                guard count > 0 else { return }
                rest = rest.dropFirst(count)
            }
        }
    }

    func read(_ count: Int) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: max(count, 1))
        while data.count < count {
            let received = recv(descriptor, &buffer, count - data.count, 0)
            guard received > 0 else { throw SocketFailure() }
            data.append(contentsOf: buffer[..<received])
        }
        return data
    }

    func close() {
        sendQueue.sync {}
        isClosed = true
        Darwin.close(descriptor)
    }
}

/// Plays the media ports of the Mac. It receives at 127.0.0.1, and it sends to ::1, where only the client listens.
final class MediaPeer {
    private let receiver: Int32
    private let sender: Int32
    let port: UInt16

    init() throws {
        sender = socket(AF_INET6, SOCK_DGRAM, 0)
        var candidate = socket(AF_INET, SOCK_DGRAM, 0)
        var candidatePort = try bindToLoopback(candidate)
        while !Self.isFree(candidatePort) {
            close(candidate)
            candidate = socket(AF_INET, SOCK_DGRAM, 0)
            candidatePort = try bindToLoopback(candidate)
        }
        (receiver, port) = (candidate, candidatePort)
    }

    /// A different program can use the port at all addresses. Then the client cannot listen there.
    private static func isFree(_ port: UInt16) -> Bool {
        (try? MediaSocket(host: .ipv4(.loopback), port: port, receiveBuffer: 1)) != nil
    }

    deinit {
        close(receiver)
        close(sender)
    }

    func send(_ packet: Data) {
        var address = sockaddr_in6()
        address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        address.sin6_family = sa_family_t(AF_INET6)
        address.sin6_port = port.bigEndian
        address.sin6_addr = in6addr_loopback
        _ = packet.withUnsafeBytes { bytes in
            withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(sender, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                }
            }
        }
    }

    func receive() throws -> Data {
        var poller = pollfd(fd: receiver, events: Int16(POLLIN), revents: 0)
        guard poll(&poller, 1, 10_000) == 1 else { throw SocketFailure() }
        var buffer = [UInt8](repeating: 0, count: 65_536)
        let count = recv(receiver, &buffer, buffer.count, 0)
        guard count > 0 else { throw SocketFailure() }
        return Data(buffer[..<count])
    }
}

private func bindToLoopback(_ descriptor: Int32) throws -> UInt16 {
    var on = Int32(1)
    setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &on, 4)
    var address = sockaddr_in()
    var size = socklen_t(MemoryLayout<sockaddr_in>.size)
    address.sin_len = UInt8(size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
    let status = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, size) + getsockname(descriptor, $0, &size) }
    }
    guard status == 0 else { throw SocketFailure() }
    return UInt16(bigEndian: address.sin_port)
}

func openStream() throws -> (ByteStream, LoopbackPeer) {
    let server = try LoopbackServer()
    let stream = ByteStream(transport: TCPTransport(endpoint: server.endpoint))
    try stream.open(timeout: 10)
    return (stream, try server.accept())
}
