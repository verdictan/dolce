import CoreGraphics
import Network

struct ClientRequest: Sendable {
    var endpoint: NWEndpoint
    var credentials: Credentials
    var usesHighPerformance: Bool
    /// The picture area in landscape.
    var picturePixels: CGSize
    /// The picture area now.
    var visiblePixels: CGSize
    var refreshRate: Int
    var onEvent: @Sendable (RFBEvent) -> Void

    func makeClient() -> any RemoteClient {
        if usesHighPerformance {
            HighPerformanceClient(
                endpoint: endpoint, credentials: credentials, display: VirtualDisplay(fitting: picturePixels),
                refreshRate: refreshRate, onEvent: onEvent
            )
        } else {
            RFBClient(endpoint: endpoint, credentials: credentials, visiblePixels: visiblePixels, onEvent: onEvent)
        }
    }
}
