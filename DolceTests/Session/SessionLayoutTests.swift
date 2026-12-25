import XCTest
@testable import Dolce

final class SessionLayoutTests: XCTestCase {
    private let insets = UIEdgeInsets(top: 60, left: 0, bottom: 30, right: 0)

    func testSideControls() {
        XCTAssertTrue(SessionLayout.hasSideControls(in: CGSize(width: 874, height: 402)))
        XCTAssertFalse(SessionLayout.hasSideControls(in: CGSize(width: 402, height: 874)))
        XCTAssertFalse(SessionLayout.hasSideControls(in: CGSize(width: 1200, height: 800)))
    }

    func testKeyboardHalves() throws {
        XCTAssertNil(SessionLayout.keyboardHalves(in: CGSize(width: 402, height: 874), insets: insets))
        XCTAssertNil(SessionLayout.keyboardHalves(in: CGSize(width: 1210, height: 834), insets: insets))
        let sides = UIEdgeInsets(top: 0, left: 62, bottom: 20, right: 0)
        let halves = try XCTUnwrap(SessionLayout.keyboardHalves(in: CGSize(width: 874, height: 402), insets: sides))
        XCTAssertEqual(halves.left.minX, 62)
        XCTAssertEqual(halves.right.maxX, 862)
        XCTAssertEqual(halves.left.size, halves.right.size)
        XCTAssertEqual(halves.left.height, 382)
        let small = try XCTUnwrap(SessionLayout.keyboardHalves(in: CGSize(width: 667, height: 375), insets: .zero))
        XCTAssertGreaterThan(small.right.minX - small.left.maxX, 340)
    }

    func testHousingInsets() {
        let sides = UIEdgeInsets(top: 0, left: 62, bottom: 20, right: 62)
        XCTAssertEqual(SessionLayout.housingInsets(sides, in: .landscapeRight).right, 0)
        XCTAssertEqual(SessionLayout.housingInsets(sides, in: .landscapeLeft).left, 0)
        XCTAssertEqual(SessionLayout.housingInsets(sides, in: .portrait), sides)
    }

    func testPictureArea() {
        func area(_ width: CGFloat, _ height: CGFloat, _ insets: UIEdgeInsets, keyboard: Bool = false) -> CGRect {
            SessionLayout.pictureArea(in: CGSize(width: width, height: height), insets: insets, isKeyboardVisible: keyboard)
        }
        let sides = UIEdgeInsets(top: 0, left: 62, bottom: 20, right: 0)
        XCTAssertEqual(area(400, 800, insets), CGRect(x: 0, y: 60, width: 400, height: 642))
        XCTAssertEqual(area(400, 800, insets, keyboard: true), CGRect(x: 0, y: 60, width: 400, height: 454))
        XCTAssertEqual(area(1200, 800, insets, keyboard: true), CGRect(x: 0, y: 0, width: 1200, height: 454))
        XCTAssertEqual(area(874, 402, sides), CGRect(x: 62, y: 0, width: 768, height: 402))
        let halves = SessionLayout.keyboardHalves(in: CGSize(width: 874, height: 402), insets: sides)!
        XCTAssertEqual(
            area(874, 402, sides, keyboard: true),
            CGRect(x: halves.left.maxX, y: 0, width: halves.right.minX - halves.left.maxX, height: 402)
        )
        XCTAssertEqual(area(10, 20, insets), CGRect(x: 0, y: 60, width: 10, height: 1))
    }
}
