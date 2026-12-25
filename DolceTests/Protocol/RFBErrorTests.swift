import XCTest
@testable import Dolce

final class RFBErrorTests: XCTestCase {
    func testDescriptions() {
        let expected: [(RFBError, String)] = [
            (.unreachable("Why."), "Cannot connect to the Mac. Why."),
            (.screenSharingOff, "Turn on Screen Sharing"),
            (.noAnswer, "turn Screen Sharing off and on again"),
            (.timedOut, "The Mac did not answer."),
            (.disconnected, "The Mac stopped the connection."),
            (.notScreenSharing, "does not have Screen Sharing"),
            (.refused("Busy"), "The Mac refused the connection. Busy"),
            (.unsupportedLogin([35, 36]), "(35 and 36)"),
            (.usernameRequired, "Type the user name"),
            (.loginFailed("No."), "are correct. No."),
            (.corruptData("detail"), "cannot read (detail)"),
            (.desktopTooLarge, "too large"),
            (.highPerformanceUnsupported, "does not have High Performance mode"),
            (.highPerformanceInUse, "A different device uses High Performance mode"),
            (.videoRefused(2, 34), "(2, 34)"),
            (.noVideo, "UDP ports 5900 and 5901"),
            (.videoUndecodable(-12_911), "(-12911)"),
        ]
        for (error, part) in expected {
            XCTAssertTrue(error.localizedDescription.contains(part), error.localizedDescription)
        }
    }

    func testOnlySomeErrorsPermitStandardMode() {
        for error in [RFBError.highPerformanceUnsupported, .videoRefused(1, 2), .noVideo, .videoUndecodable(3)] {
            XCTAssertTrue(error.isHighPerformanceUnavailable)
        }
        for error in [RFBError.highPerformanceInUse, .timedOut, .loginFailed("")] {
            XCTAssertFalse(error.isHighPerformanceUnavailable)
        }
    }
}
