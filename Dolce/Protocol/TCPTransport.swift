import Foundation
import Network

/// `open` and `receive` block the thread. You can call the other functions from all threads.
final class TCPTransport: @unchecked Sendable {
    final class Mailbox: @unchecked Sendable {
        var data: Data?
        var error: NWError?
        let ready = DispatchSemaphore(value: 0)

        func record(_ state: NWConnection.State) {
            switch state {
            case .ready:
                error = nil
                ready.signal()
            case .failed(let reason), .waiting(let reason):
                error = reason
                if case .failed = state { ready.signal() }
                if case .posix(.ECONNREFUSED) = reason { ready.signal() }
            case .cancelled:
                error = .posix(.ECANCELED)
                ready.signal()
            default:
                break
            }
        }
    }

    private static let maximumReceive = 1 << 20
    /// A change between two Wi-Fi access points can take the network away for a moment.
    private static let networkLossDelay = 1.0

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "dolce.network", qos: .userInteractive)
    private var isViable = true
    private var hasLostNetwork = false

    init(endpoint: NWEndpoint) {
        let parameters = NWParameters(tls: nil, tcp: .interactive)
        parameters.serviceClass = .interactiveVideo
        connection = NWConnection(to: endpoint, using: parameters)
    }

    func open(timeout: TimeInterval) throws {
        let mailbox = Mailbox()
        connection.stateUpdateHandler = mailbox.record
        connection.start(queue: queue)
        let result = mailbox.ready.wait(timeout: .now() + timeout)
        let error = queue.sync { mailbox.error }
        queue.async { [connection] in connection.stateUpdateHandler = nil }
        if let failure = Self.failure(error, result) { throw failure }
        connection.viabilityUpdateHandler = { [weak self] isViable in self?.viabilityChanged(to: isViable) }
    }

    private func viabilityChanged(to newValue: Bool) {
        isViable = newValue
        guard !newValue else { return }
        queue.asyncAfter(deadline: .now() + Self.networkLossDelay) { [weak self] in
            guard let self, !isViable else { return }
            hasLostNetwork = true
            connection.cancel()
        }
    }

    static func failure(_ error: NWError?, _ result: DispatchTimeoutResult) -> RFBError? {
        if case .posix(.ECONNREFUSED) = error {
            return .screenSharingOff
        }
        if error != nil {
            return .unreachable(String(localized: "Make sure that the address is correct and that the Mac is on."))
        }
        return result == .timedOut ? .timedOut : nil
    }

    func close() { connection.cancel() }

    var remoteHost: NWEndpoint.Host? {
        guard case .hostPort(let host, _) = connection.currentPath?.remoteEndpoint else { return nil }
        return host
    }

    var interface: NWInterface.InterfaceType? { connection.currentPath?.availableInterfaces.first?.type }

    func send(_ data: Data, onAccepted: @escaping @Sendable () -> Void) {
        connection.send(content: data, completion: .contentProcessed { _ in onAccepted() })
    }

    /// Gives one or more bytes. Without a timeout, silence is normal.
    func receive(timeout: TimeInterval?) throws -> Data {
        let mailbox = Mailbox()
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maximumReceive) { data, _, _, error in
            mailbox.data = data
            mailbox.error = error
            mailbox.ready.signal()
        }
        guard mailbox.ready.wait(timeout: timeout.map { .now() + $0 } ?? .distantFuture) == .success else {
            connection.cancel()
            throw RFBError.noAnswer
        }
        guard let data = mailbox.data, !data.isEmpty else {
            let isNetworkLost = mailbox.error?.isNetworkLoss == true || queue.sync { hasLostNetwork }
            throw isNetworkLost ? RFBError.networkLost : RFBError.disconnected
        }
        return data
    }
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
