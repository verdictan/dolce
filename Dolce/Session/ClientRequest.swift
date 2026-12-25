import CoreGraphics
import Network

struct ClientRequest: Sendable {
    var endpoint: NWEndpoint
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
            RFBClient(
                transport: TCPTransport(endpoint: endpoint), credentials: credentials, visiblePixels: visiblePixels, onEvent: onEvent
            )
        }
    }
}
