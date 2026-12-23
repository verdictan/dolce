import dnssd
import Network
import Observation

@MainActor
@Observable
final class MacBrowser {
    private(set) var nearby: [SavedMac.Address] = []
    private(set) var isBlocked = false
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var restart: Task<Void, Never>?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: "_rfb._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let addresses = Set(results.compactMap { result -> SavedMac.Address? in
                guard case .service(let name, let type, let domain, _) = result.endpoint else { return nil }
                return .bonjour(name: name, type: type, domain: domain)
            })
            MainActor.assumeIsolated { self?.nearby = addresses.sorted { $0.displayName < $1.displayName } }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.handle(state) }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        restart?.cancel()
        restart = nil
        browser?.stateUpdateHandler = nil
        browser?.cancel()
        browser = nil
    }

    private func handle(_ state: NWBrowser.State) {
        isBlocked = if case .waiting(.dns(let code)) = state { Int(code) == kDNSServiceErr_PolicyDenied } else { false }
        if case .failed = state { restartLater() }
    }

    private func restartLater() {
        stop()
        restart = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.start() }
        }
    }
}
