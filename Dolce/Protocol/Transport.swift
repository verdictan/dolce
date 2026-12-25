import Foundation
import Network

/// A connection that carries bytes. `open` and `receive` block the thread. You can call the other functions from all threads.
protocol Transport: AnyObject, Sendable {
    func open(timeout: TimeInterval) throws
    func close()
    func send(_ data: Data, onAccepted: @escaping @Sendable () -> Void)
    /// Gives one or more bytes. Without a timeout, silence is normal.
    func receive(timeout: TimeInterval?) throws -> Data
    var remoteHost: NWEndpoint.Host? { get }
    var interface: NWInterface.InterfaceType? { get }
}

extension NWProtocolTCP.Options {
    static var interactive: NWProtocolTCP.Options {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 4
        return tcp
    }
}

extension NWError {
    /// If the Mac stops the connection, the error is different or there is none.
    var isNetworkLoss: Bool {
        guard case .posix(let code) = self else { return false }
        return [.ETIMEDOUT, .ENETDOWN, .ENETUNREACH, .EHOSTUNREACH].contains(code)
    }
}
