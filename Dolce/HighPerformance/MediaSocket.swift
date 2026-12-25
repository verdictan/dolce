import Foundation
import Network
import Synchronization

/// The Mac sends from a port and to a port with the same number.
final class MediaSocket {
    private static let usedPorts = Mutex<[UInt16: Int]>([:])

    let descriptor: Int32
    private let port: UInt16
    /// Two Macs can use the same port. Then the second socket gets only the packets of its own Mac.
    private let isConnected: Bool
    private var macAddress: sockaddr_in6

    init(host: NWEndpoint.Host, port: UInt16, receiveBuffer: Int32) throws {
        macAddress = try Self.address(of: host, port: port)
        descriptor = socket(AF_INET6, SOCK_DGRAM, 0)
        self.port = port
        isConnected = Self.usedPorts.withLock { ports in
            defer { ports[port, default: 0] += 1 }
            return ports[port, default: 0] > 0
        }
        var (off, on, buffer) = (Int32(0), Int32(1), receiveBuffer)
        let size = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(descriptor, IPPROTO_IPV6, IPV6_V6ONLY, &off, size)
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &on, size)
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEPORT, &on, size)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVBUF, &buffer, size)
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        var local = sockaddr_in6()
        local.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        local.sin6_family = sa_family_t(AF_INET6)
        local.sin6_port = port.bigEndian
        var status = Self.withAddress(&local) { bind(descriptor, $0, $1) }
        if status == 0, isConnected { status = Self.withAddress(&macAddress) { connect(descriptor, $0, $1) } }
        guard status == 0 else {
            let reason = String(cString: strerror(errno))
            throw RFBError.unreachable(String(localized: "UDP port \(String(port)): \(reason)."))
        }
    }

    deinit {
        Darwin.close(descriptor)
        Self.usedPorts.withLock { $0[port, default: 1] -= 1 }
    }

    func receive(into buffer: UnsafeMutableRawBufferPointer) -> Int? {
        let count = recv(descriptor, buffer.baseAddress, buffer.count, 0)
        return count > 0 ? count : nil
    }

    func send(_ packet: Data) {
        packet.withUnsafeBytes { bytes in
            if isConnected {
                _ = Darwin.send(descriptor, bytes.baseAddress, bytes.count, 0)
                return
            }
            _ = Self.withAddress(&macAddress) { sendto(descriptor, bytes.baseAddress, bytes.count, 0, $0, $1) }
        }
    }

    private static func withAddress<T>(_ address: inout sockaddr_in6, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
        }
    }

    private static func address(of host: NWEndpoint.Host, port: UInt16) throws -> sockaddr_in6 {
        let mappedPrefix = [UInt8](repeating: 0, count: 10) + [0xFF, 0xFF]
        var result = sockaddr_in6()
        result.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        result.sin6_family = sa_family_t(AF_INET6)
        result.sin6_port = port.bigEndian
        let bytes: [UInt8]
        switch host {
        case .ipv4(let address):
            bytes = mappedPrefix + address.rawValue
        case .ipv6(let address):
            bytes = Array(address.rawValue)
            result.sin6_scope_id = UInt32(address.interface?.index ?? 0)
        default:
            throw RFBError.unreachable(String(localized: "The network did not give an IP address."))
        }
        withUnsafeMutableBytes(of: &result.sin6_addr) { $0.copyBytes(from: bytes) }
        return result
    }
}
