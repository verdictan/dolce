import Network
import Observation

@MainActor
@Observable
final class MacBrowser {
    private(set) var nearby: [SavedMac.Address] = []
    private(set) var isBlocked = false
    @ObservationIgnored private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: "_rfb._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let addresses = Set(results.compactMap { result -> SavedMac.Address? in
                guard case .service(let name, let type, let domain, _) = result.endpoint else { return nil }
                return .bonjour(name: name, type: type, domain: domain)
            })
            DispatchQueue.main.async { self?.nearby = addresses.sorted { $0.displayName < $1.displayName } }
        }
        browser.stateUpdateHandler = { [weak self] state in
            let isBlocked = if case .waiting = state { true } else { false }
            DispatchQueue.main.async { self?.isBlocked = isBlocked }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}

extension SavedMac.Address {
    var displayName: String {
        switch self {
        case .bonjour(let name, _, _): name
        case .host(let host, _): host
        }
    }
}
