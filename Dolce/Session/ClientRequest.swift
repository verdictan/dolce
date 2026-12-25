import CoreGraphics
import Network

struct ClientRequest: Sendable {
    var endpoint: NWEndpoint
    /// The Remote Login of the Mac. Without it, Standard mode encrypts only the login.
    var sshEndpoint: NWEndpoint?
    var identity: MacIdentity?
    var credentials: Credentials
    var usesHighPerformance: Bool
    var display: VirtualDisplay
    /// The picture area now.
    var visiblePixels: CGSize
    var refreshRate: Int
    var onEvent: @Sendable (RFBEvent) -> Void

    func makeClient() -> any RemoteClient {
        if usesHighPerformance {
            HighPerformanceClient(
                endpoint: endpoint, credentials: credentials, display: display,
                refreshRate: refreshRate, onEvent: onEvent
            )
        } else {
            RFBClient(transport: transport, credentials: credentials, visiblePixels: visiblePixels, onEvent: onEvent)
        }
    }

    private var transport: any Transport {
        guard let sshEndpoint else { return TCPTransport(endpoint: endpoint) }
        return SSHTunnel(endpoint: sshEndpoint, credentials: credentials, knownIdentity: identity?.key) { [onEvent] key in
            onEvent(.identified(MacIdentity(key: key)))
        }
    }
}
