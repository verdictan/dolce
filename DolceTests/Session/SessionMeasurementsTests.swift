import XCTest
@testable import Dolce

@MainActor
final class SessionMeasurementsTests: XCTestCase {
    func testKeyToPicture() {
        let measurements = SessionMeasurements()
        XCTAssertNil(measurements.typicalKeyDelay)
        measurements.pictureShown(arrival: 1, appearance: 1.01)
        XCTAssertEqual(measurements.keyDelays, [])

        measurements.keyPressed(at: 2)
        measurements.pictureShown(arrival: 1.99, appearance: 2.01)
        XCTAssertEqual(measurements.keyDelays, [], "This picture left the Mac before the key")
        measurements.keyPressed(at: 2.02)
        measurements.pictureShown(arrival: 2.05, appearance: 2.06)
        XCTAssertEqual(measurements.keyDelays[0], 0.06, accuracy: 1e-6)

        measurements.keyPressed(at: 3)
        measurements.keyPressed(at: 10)
        measurements.pictureShown(arrival: 10.02, appearance: 10.03)
        XCTAssertEqual(measurements.keyDelays[1], 0.03, accuracy: 1e-6, "A key without an answer does not count")
    }
}
