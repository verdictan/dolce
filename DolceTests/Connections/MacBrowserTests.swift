import dnssd
import Network
import XCTest
@testable import Dolce

@MainActor
final class MacBrowserTests: XCTestCase {
    private let timing = ManualTiming()
    private var browsers: [FakeServiceBrowser] = []
    private lazy var browser = MacBrowser(timing: timing.timing) { [unowned self] in
        browsers.append(FakeServiceBrowser())
        return browsers.last!
    }

    override func tearDown() async throws {
        browser.stop()
        timing.wake()
    }

    func testNearbyMacsAreInAlphabeticalOrder() {
        func service(_ name: String) -> NWEndpoint { .service(name: name, type: "_rfb._tcp", domain: "local.", interface: nil) }
        browser.show([service("B"), .hostPort(host: "a", port: 1), service("A"), service("B")])
        XCTAssertEqual(browser.nearby.map(\.displayName), ["A", "B"])
    }

    func testBlockedNetwork() {
        browser.handle(.waiting(.dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied))))
        XCTAssertTrue(browser.isBlocked)
        browser.handle(.waiting(.dns(DNSServiceErrorType(kDNSServiceErr_NoSuchName))))
        XCTAssertFalse(browser.isBlocked)
        browser.handle(.ready)
        XCTAssertFalse(browser.isBlocked)
    }

    func testStartAndStop() {
        browser.start()
        browser.start()
        XCTAssertEqual(browsers.map(\.starts), [1])
        browsers[0].stateUpdateHandler?(.ready)
        browser.show([.service(name: "A", type: "_rfb._tcp", domain: "local.", interface: nil)])
        browsers[0].browseResultsChangedHandler?([], [])
        XCTAssertEqual(browser.nearby, [])
        browser.stop()
        XCTAssertEqual(browsers[0].cancels, 1)
        XCTAssertNil(browsers[0].stateUpdateHandler)
        XCTAssertFalse(browser.isBrowsing)
    }

    func testAFailureStartsAgainAfterOneSecond() {
        browser.start()
        browser.handle(.failed(.posix(.ENETDOWN)))
        XCTAssertFalse(browser.isBrowsing)
        waitUntil { timing.sleeperCount == 1 }
        XCTAssertEqual(timing.sleeps, [.seconds(1)])
        timing.wake()
        waitUntil { browser.isBrowsing }
    }

    func testStopCancelsTheNewStart() {
        browser.handle(.failed(.posix(.ENETDOWN)))
        waitUntil { timing.sleeperCount == 1 }
        browser.stop()
        waitUntil { timing.sleeperCount == 0 }
        RunLoop.main.run(until: .now + 0.02)
        XCTAssertFalse(browser.isBrowsing)
    }
}
