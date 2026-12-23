import XCTest
@testable import Dolce

final class ViewportTests: XCTestCase {
    private var viewport = Viewport()

    override func setUp() {
        viewport = Viewport()
        viewport.desktop = CGSize(width: 200, height: 100)
        viewport.area = CGRect(x: 10, y: 20, width: 100, height: 100)
        viewport.reset()
    }

    func testFit() {
        XCTAssertEqual(viewport.scale, 0.5)
        XCTAssertEqual(viewport.frame, CGRect(x: 10, y: 45, width: 100, height: 50))
        XCTAssertEqual(viewport.visibleFrame, viewport.frame)
        viewport.isTopAligned = true
        XCTAssertEqual(viewport.frame.minY, 20)
    }

    func testPoints() {
        XCTAssertEqual(viewport.desktopPoint(CGPoint(x: 60, y: 70)), CGPoint(x: 100, y: 50))
        XCTAssertEqual(viewport.desktopPoint(CGPoint(x: 0, y: 500)), CGPoint(x: 0, y: 99))
        XCTAssertEqual(viewport.screenPoint(CGPoint(x: 100, y: 50)), CGPoint(x: 60, y: 70))
        XCTAssertEqual(viewport.clampToDesktop(CGPoint(x: 900, y: -1)), CGPoint(x: 199, y: 0))
    }

    func testZoomKeepsTheAnchor() {
        let anchor = CGPoint(x: 40, y: 70)
        let before = viewport.desktopPoint(anchor)
        viewport.zoom(by: 4, around: anchor)
        XCTAssertEqual(viewport.zoom, 4)
        XCTAssertEqual(viewport.desktopPoint(anchor), before)
        viewport.zoom(by: 100, around: anchor)
        XCTAssertEqual(viewport.zoom, 6)
        viewport.zoom(by: 0.001, around: anchor)
        XCTAssertEqual(viewport.zoom, 1)
    }

    func testPanStopsAtTheEdges() {
        viewport.zoom(by: 4, around: CGPoint(x: 60, y: 70))
        viewport.pan(by: CGPoint(x: 1000, y: 1000))
        XCTAssertEqual(viewport.frame.origin, CGPoint(x: 10, y: 20))
        viewport.pan(by: CGPoint(x: -20, y: -10))
        XCTAssertEqual(viewport.frame.origin, CGPoint(x: -10, y: 10))
    }

    func testReveal() {
        viewport.zoom(by: 6, around: CGPoint(x: 60, y: 70))
        viewport.reveal(CGPoint(x: 0, y: 99))
        let shown = viewport.screenPoint(CGPoint(x: 0, y: 99))
        XCTAssertTrue(viewport.area.insetBy(dx: -1, dy: -1).contains(shown), "\(shown)")
        let frame = viewport.frame
        viewport.reveal(viewport.desktopPoint(CGPoint(x: 60, y: 70)))
        XCTAssertEqual(viewport.frame, frame)
    }
}
