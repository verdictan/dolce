import Foundation
import Network
@preconcurrency import NIOCore
import NIOFoundationCompat
@preconcurrency import NIOSSH
import NIOTransportServices

/// Carries the Standard mode through the Remote Login of the Mac. Thus, SSH encrypts all data.
final class SSHTunnel: Transport, @unchecked Sendable {
    private static let maximumWaitingBytes = 4 << 20

    private let endpoint: NWEndpoint
    private let screenSharingPort: Int
    private let credentials: Credentials
    private let knownIdentity: String?
    private let onIdentity: @Sendable (String) -> Void

    /// Protects the variables below.
    private let condition = NSCondition()
    private var connection: (any Channel)?
    private var tunnel: (any Channel)?
    private var waiting = Data()
    private var failure: RFBError?
    private var identity: String?
    private var isViable = true
    private var hasOfferedPassword = false

    init(
        endpoint: NWEndpoint, screenSharingPort: UInt16 = SavedMac.Address.standardPort, credentials: Credentials,
        knownIdentity: String?, onIdentity: @escaping @Sendable (String) -> Void
    ) {
        self.endpoint = endpoint
        self.screenSharingPort = Int(screenSharingPort)
        self.credentials = credentials
        self.knownIdentity = knownIdentity
        self.onIdentity = onIdentity
    }

    // MARK: Transport

    func open(timeout: TimeInterval) throws {
        let start = NIOTSConnectionBootstrap(group: NIOTSEventLoopGroup.singleton)
            .tcpOptions(.interactive)
            .configureNWParameters { $0.serviceClass = .interactiveVideo }
            .connectTimeout(.milliseconds(Int64(timeout * 1000)))
            .channelInitializer { channel in channel.eventLoop.makeCompletedFuture { try self.prepare(channel) } }
        start.connect(endpoint: endpoint).whenComplete { result in
            switch result {
            case .success(let channel): self.openTunnel(through: channel)
            case .failure: self.end(with: .remoteLoginNotFound)
            }
        }
        let deadline = Date(timeIntervalSinceNow: timeout)
        let failure = condition.withLock {
            while tunnel == nil, self.failure == nil, condition.wait(until: deadline) {}
            return tunnel == nil ? self.failure ?? .noAnswer : nil
        }
        guard let failure else { return }
        end(with: failure)
        throw failure
    }

    func close() { end(with: .disconnected) }

    func send(_ data: Data, onAccepted: @escaping @Sendable () -> Void) {
        guard let tunnel = condition.withLock({ tunnel }) else { return onAccepted() }
        tunnel.writeAndFlush(ByteBuffer(data: data)).whenComplete { _ in onAccepted() }
    }

    func receive(timeout: TimeInterval?) throws -> Data {
        let deadline = timeout.map { Date(timeIntervalSinceNow: $0) } ?? .distantFuture
        let (data, failure, wasFull) = condition.withLock {
            while waiting.isEmpty, self.failure == nil, condition.wait(until: deadline) {}
            defer { waiting = Data() }
            return (waiting, self.failure, waiting.count >= Self.maximumWaitingBytes)
        }
        if !data.isEmpty {
            if wasFull { condition.withLock { tunnel }?.read() }
            return data
        }
        let reason = failure ?? .noAnswer
        end(with: reason)
        throw reason
    }

    var remoteHost: NWEndpoint.Host? { nil }

    private(set) var interface: NWInterface.InterfaceType?

    // MARK: Connection

    private func prepare(_ channel: any Channel) throws {
        let isEnded = condition.withLock {
            connection = channel
            return failure != nil
        }
        if isEnded { throw RFBError.disconnected }
        channel.closeFuture.whenComplete { _ in self.end(with: .disconnected) }
        try channel.pipeline.syncOperations.addHandlers([
            NIOSSHHandler(
                role: .client(.init(userAuthDelegate: self, serverAuthDelegate: self)),
                allocator: channel.allocator, inboundChildChannelInitializer: nil
            ),
            ConnectionObserver(tunnel: self),
        ])
    }

    private func openTunnel(through channel: any Channel) {
        let opened = channel.eventLoop.makePromise(of: (any Channel).self)
        opened.futureResult.whenComplete { result in
            switch result {
            case .success(let tunnel):
                self.interface = (try? channel.syncOptions?.getOption(NIOTSChannelOptions.currentPath))?.availableInterfaces.first?.type
                self.opened(tunnel)
            case .failure(let error):
                let isRejected = (error as? NIOSSHError)?.type == .channelSetupRejected
                self.end(with: isRejected ? .screenSharingOff : .disconnected)
            }
        }
        do {
            let target = SSHChannelType.DirectTCPIP(
                targetHost: "localhost", targetPort: screenSharingPort, originatorAddress: try SocketAddress(ipAddress: "127.0.0.1", port: 0)
            )
            try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self).createChannel(opened, channelType: .directTCPIP(target)) { tunnel, _ in
                tunnel.eventLoop.makeCompletedFuture {
                    try tunnel.syncOptions?.setOption(.autoRead, value: false)
                    try tunnel.pipeline.syncOperations.addHandler(TunnelContent(tunnel: self))
                }
            }
        } catch {
            opened.fail(error)
        }
    }

    private func opened(_ channel: any Channel) {
        let identity = condition.withLock {
            tunnel = channel
            condition.broadcast()
            return self.identity
        }
        if let identity { onIdentity(identity) }
        channel.read()
    }

    /// The first reason stays.
    fileprivate func end(with reason: RFBError) {
        let connection = condition.withLock {
            if failure == nil { failure = reason }
            condition.broadcast()
            return self.connection
        }
        connection?.close(promise: nil)
    }

    fileprivate func received(_ buffer: ByteBuffer) {
        condition.withLock {
            waiting.append(contentsOf: buffer.readableBytesView)
            condition.signal()
        }
    }

    fileprivate var wantsMore: Bool { condition.withLock { waiting.count < Self.maximumWaitingBytes } }

    fileprivate func viabilityChanged(to newValue: Bool, on loop: any EventLoop) {
        condition.withLock { isViable = newValue }
        guard !newValue else { return }
        loop.scheduleTask(in: .milliseconds(Int64(TCPTransport.networkLossDelay * 1000))) {
            if !self.condition.withLock({ self.isViable }) { self.end(with: .networkLost) }
        }
    }
}

extension SSHTunnel: NIOSSHClientServerAuthenticationDelegate {
    /// SSH gives the password to this computer. Thus, a different computer at the same address must not get it.
    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let presented = String(openSSHPublicKey: hostKey)
        guard knownIdentity == nil || knownIdentity == presented else {
            end(with: .identityChanged)
            return validationCompletePromise.fail(RFBError.identityChanged)
        }
        condition.withLock { identity = presented }
        validationCompletePromise.succeed(())
    }
}

extension SSHTunnel: NIOSSHClientUserAuthenticationDelegate {
    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods, nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        guard !hasOfferedPassword, availableMethods.contains(.password) else {
            end(with: .remoteLoginRefused)
            return nextChallengePromise.fail(RFBError.remoteLoginRefused)
        }
        hasOfferedPassword = true
        nextChallengePromise.succeed(NIOSSHUserAuthenticationOffer(
            username: credentials.username, serviceName: "", offer: .password(.init(password: credentials.password))
        ))
    }
}

private final class ConnectionObserver: ChannelInboundHandler {
    typealias InboundIn = Any

    private let tunnel: SSHTunnel

    init(tunnel: SSHTunnel) { self.tunnel = tunnel }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case let event as NIOTSNetworkEvents.WaitingForConnectivity where event.transientError == .posix(.ECONNREFUSED):
            tunnel.end(with: .remoteLoginOff)
        case let event as NIOTSNetworkEvents.ViabilityUpdate:
            tunnel.viabilityChanged(to: event.isViable, on: context.eventLoop)
        default:
            context.fireUserInboundEventTriggered(event)
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        tunnel.end(with: (error as? NWError)?.isNetworkLoss == true ? .networkLost : .disconnected)
    }
}

private final class TunnelContent: ChannelDuplexHandler {
    typealias InboundIn = SSHChannelData
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    private let tunnel: SSHTunnel

    init(tunnel: SSHTunnel) { self.tunnel = tunnel }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let content = unwrapInboundIn(data)
        if case .channel = content.type, case .byteBuffer(let buffer) = content.data { tunnel.received(buffer) }
    }

    func channelReadComplete(context: ChannelHandlerContext) {
        if tunnel.wantsMore { context.read() }
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        context.write(wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(unwrapOutboundIn(data)))), promise: promise)
    }

    func channelInactive(context: ChannelHandlerContext) { tunnel.end(with: .disconnected) }
}
