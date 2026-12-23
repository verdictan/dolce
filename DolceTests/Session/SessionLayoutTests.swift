import XCTest
@testable import Dolce

final class SessionLayoutTests: XCTestCase {
    private let insets = UIEdgeInsets(top: 60, left: 0, bottom: 30, right: 0)

    func testSideControls() {
        XCTAssertTrue(SessionLayout.hasSideControls(in: CGSize(width: 874, height: 402)))
        XCTAssertFalse(SessionLayout.hasSideControls(in: CGSize(width: 402, height: 874)))
        XCTAssertFalse(SessionLayout.hasSideControls(in: CGSize(width: 1200, height: 800)))
    }

    func testPictureArea() {
        func area(_ width: CGFloat, _ height: CGFloat, _ insets: UIEdgeInsets, keyboard: Bool = false) -> CGRect {
            SessionLayout.pictureArea(in: CGSize(width: width, height: height), insets: insets, isKeyboardVisible: keyboard)
        }
        let sides = UIEdgeInsets(top: 0, left: 62, bottom: 20, right: 50)
        XCTAssertEqual(area(400, 800, insets), CGRect(x: 0, y: 60, width: 400, height: 642))
        XCTAssertEqual(area(400, 800, insets, keyboard: true), CGRect(x: 0, y: 60, width: 400, height: 650))
        XCTAssertEqual(area(800, 400, sides), CGRect(x: 106, y: 0, width: 588, height: 400))
        XCTAssertEqual(area(800, 400, sides, keyboard: true), CGRect(x: 62, y: 0, width: 676, height: 320))
        XCTAssertEqual(area(10, 20, insets), CGRect(x: 0, y: 60, width: 10, height: 1))
    }

    func testLandscapePicture() {
        XCTAssertEqual(
            SessionLayout.landscapePicture(in: CGSize(width: 402, height: 874), insets: insets), CGSize(width: 666, height: 402)
        )
        XCTAssertEqual(
            SessionLayout.landscapePicture(in: CGSize(width: 1200, height: 800), insets: insets), CGSize(width: 1200, height: 702)
        )
    }
}
