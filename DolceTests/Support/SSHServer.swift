import CryptoKit
import Foundation
import Network
@preconcurrency import NIOCore
@preconcurrency import NIOSSH
import NIOTransportServices
@testable import Dolce

/// A Remote Login server on 127.0.0.1 that forwards connections as a Mac does.
final class SSHServer: @unchecked Sendable {
    let port: UInt16
    let passwords = Mail<String>()
    private let listener: any Channel

    var endpoint: NWEndpoint { .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!) }

    init(key: Curve25519.Signing.PrivateKey = .init()) throws {
        let login = Login(passwords: passwords)
        listener = try NIOTSListenerBootstrap(group: NIOTSEventLoopGroup.singleton)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(NIOSSHHandler(
                        role: .server(SSHServerConfiguration(hostKeys: [NIOSSHPrivateKey(ed25519Key: key)], userAuthDelegate: login)),
                        allocator: channel.allocator, inboundChildChannelInitializer: Self.forward
                    ))
                }
            }
            .bind(host: "127.0.0.1", port: 0).wait()
        port = UInt16(listener.localAddress!.port!)
    }

    deinit { listener.close(promise: nil) }

    private static func forward(_ channel: any Channel, _ type: SSHChannelType) -> EventLoopFuture<Void> {
        guard case .directTCPIP(let target) = type else { return channel.eventLoop.makeFailedFuture(SocketFailure()) }
        return NIOTSConnectionBootstrap(group: channel.eventLoop)
            .channelOption(NIOTSChannelOptions.waitForActivity, value: false)
            .connect(host: target.targetHost, port: target.targetPort)
            .flatMapThrowing { mac in
                try channel.pipeline.syncOperations.addHandler(FromClient(mac: mac))
                try mac.pipeline.syncOperations.addHandler(FromMac(client: channel))
            }
    }

    private struct Login: NIOSSHServerUserAuthenticationDelegate {
        let passwords: Mail<String>
        let supportedAuthenticationMethods = NIOSSHAvailableUserAuthenticationMethods.password

        func requestReceived(
            request: NIOSSHUserAuthenticationRequest, responsePromise: EventLoopPromise<NIOSSHUserAuthenticationOutcome>
        ) {
            guard case .password(let offer) = request.request else { return responsePromise.succeed(.failure) }
            passwords.post(offer.password)
            let isCorrect = request.username == LoginServer.account.username && offer.password == LoginServer.account.password
            responsePromise.succeed(isCorrect ? .success : .failure)
        }
    }

    private final class FromClient: ChannelDuplexHandler {
        typealias InboundIn = SSHChannelData
        typealias OutboundIn = ByteBuffer
        typealias OutboundOut = SSHChannelData
        private let mac: any Channel
        init(mac: any Channel) { self.mac = mac }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            if case .byteBuffer(let buffer) = unwrapInboundIn(data).data { mac.writeAndFlush(buffer, promise: nil) }
        }

        func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
            context.write(wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(unwrapOutboundIn(data)))), promise: promise)
        }

        func channelInactive(context: ChannelHandlerContext) { mac.close(promise: nil) }
    }

    private final class FromMac: ChannelInboundHandler {
        typealias InboundIn = ByteBuffer
        private let client: any Channel
        init(client: any Channel) { self.client = client }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            client.writeAndFlush(unwrapInboundIn(data), promise: nil)
        }

        func channelInactive(context: ChannelHandlerContext) { client.close(promise: nil) }
    }
}
