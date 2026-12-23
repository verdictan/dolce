import Foundation

struct ProtocolBuffer {
    private(set) var data = Data()

    init(_ build: (inout Self) -> Void) { build(&self) }

    mutating func add(_ field: UInt64, _ value: UInt64) {
        appendNumber(field << 3)
        appendNumber(value)
    }

    mutating func add(_ field: UInt64, _ text: String) { add(field, Data(text.utf8)) }
    mutating func add(_ field: UInt64, _ message: ProtocolBuffer) { add(field, message.data) }

    private mutating func add(_ field: UInt64, _ bytes: Data) {
        appendNumber(field << 3 | 2)
        appendNumber(UInt64(bytes.count))
        data.append(bytes)
    }

    private mutating func appendNumber(_ number: UInt64) {
        var rest = number
        while rest >= 0x80 {
            data.append(UInt8(truncatingIfNeeded: rest) | 0x80)
            rest >>= 7
        }
        data.append(UInt8(rest))
    }
}
