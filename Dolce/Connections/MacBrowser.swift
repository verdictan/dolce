import dnssd
import Network
import Observation

protocol ServiceBrowser: AnyObject {
    var stateUpdateHandler: (@Sendable (NWBrowser.State) -> Void)? { get set }
    var browseResultsChangedHandler: (@Sendable (Set<NWBrowser.Result>, Set<NWBrowser.Result.Change>) -> Void)? { get set }
    func start(queue: DispatchQueue)
    func cancel()
}

extension NWBrowser: ServiceBrowser {}

@MainActor
@Observable
final class MacBrowser {
    private(set) var nearby: [SavedMac.Address] = []
    private(set) var isBlocked = false
    @ObservationIgnored private var browser: (any ServiceBrowser)?
    @ObservationIgnored private var restart: Task<Void, Never>?

    @ObservationIgnored private let makeBrowser: () -> any ServiceBrowser
    @ObservationIgnored private let timing: Timing

    var isBrowsing: Bool { browser != nil }

    init(
        timing: Timing = .system,
        makeBrowser: @escaping () -> any ServiceBrowser = { NWBrowser(for: .bonjour(type: "_rfb._tcp", domain: nil), using: .tcp) }
    ) {
        self.makeBrowser = makeBrowser
        self.timing = timing
    }

    func start() {
        guard browser == nil else { return }
        let browser = makeBrowser()
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.show(results.map(\.endpoint)) }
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

    func show(_ endpoints: [NWEndpoint]) {
        let addresses = Set(endpoints.compactMap { endpoint -> SavedMac.Address? in
            guard case .service(let name, let type, let domain, _) = endpoint else { return nil }
            return .bonjour(name: name, type: type, domain: domain)
        })
        nearby = addresses.sorted { $0.displayName < $1.displayName }
    }

    func handle(_ state: NWBrowser.State) {
        isBlocked = if case .waiting(.dns(let code)) = state { Int(code) == kDNSServiceErr_PolicyDenied } else { false }
        if case .failed = state { restartLater() }
    }

    private func restartLater() {
        stop()
        restart = Task { [weak self, timing] in
            await timing.sleep(.seconds(1))
            if !Task.isCancelled { self?.start() }
        }
    }
}
