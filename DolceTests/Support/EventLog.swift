import Foundation
import XCTest
@testable import Dolce

/// Collects values from other threads. `next` waits for a value and not for a time.
final class Mail<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private let ready = DispatchSemaphore(value: 0)
    private var values: [Value] = []

    var count: Int { lock.withLock { values.count } }

    func post(_ value: Value) {
        lock.withLock { values.append(value) }
        ready.signal()
    }

    func next(file: StaticString = #filePath, line: UInt = #line) throws -> Value {
        guard ready.wait(timeout: .now() + 10) == .success else {
            XCTFail("No value arrived", file: file, line: line)
            throw RFBError.timedOut
        }
        return lock.withLock { values.removeFirst() }
    }
}

typealias EventLog = Mail<RFBEvent>

extension Mail<RFBEvent> {
    func nextError() throws -> RFBError? {
        while true {
            if case .ended(let error) = try next() { return error as? RFBError }
        }
    }

    func expectFrame(file: StaticString = #filePath, line: UInt = #line) throws {
        guard case .framePresented = try next() else { return XCTFail("Not a frame", file: file, line: line) }
    }

    func expectCorruptData(_ detail: String, file: StaticString = #filePath, line: UInt = #line) throws {
        guard case .corruptData(let found)? = try nextError() else {
            return XCTFail("Not corrupt data", file: file, line: line)
        }
        XCTAssertEqual(found, detail, file: file, line: line)
    }
}

func assertThrows<T>(
    _ expected: RFBError, file: StaticString = #filePath, line: UInt = #line, _ body: () throws -> T
) {
    XCTAssertThrowsError(try body(), file: file, line: line) {
        XCTAssertEqual(String(describing: $0), String(describing: expected), file: file, line: line)
    }
}
