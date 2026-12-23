import Foundation
import XCTest

/// Runs the main run loop until the condition is true. The limit applies only to a failure.
func waitUntil(_ limit: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line, _ condition: () throws -> Bool) rethrows {
    let end = Date.now + limit
    while try !condition() {
        guard Date.now < end else { return XCTFail("The condition did not become true", file: file, line: line) }
        RunLoop.main.run(until: .now + 0.005)
    }
}
