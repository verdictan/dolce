import Foundation
@testable import Dolce

func be16(_ values: Int...) -> Data { values.reduce(into: Data()) { $0.append(bigEndian: UInt16($1)) } }
func be32(_ values: Int...) -> Data { values.reduce(into: Data()) { $0.append(bigEndian: UInt32($1)) } }
func signed32(_ value: Int32) -> Data { var data = Data(); data.append(bigEndian: value); return data }
func text(_ string: String) -> Data { Data(string.utf8) }

func hex(_ string: String) -> [UInt8] {
    let digits = Array(string.filter { !$0.isWhitespace })
    return stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...($0 + 1)]), radix: 16)! }
}

extension Data {
    var bytes: [UInt8] { [UInt8](self) }
}

final class MemoryReader: ByteReader {
    private var memory: [UnsafeMutableRawBufferPointer] = []
    private var rest: Data

    init(_ data: Data) { rest = Data(data) }
    deinit { memory.forEach { $0.deallocate() } }

    var remaining: Int { rest.count }

    func read(_ count: Int) throws -> UnsafeRawBufferPointer {
        guard rest.count >= count else { throw RFBError.disconnected }
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: count, alignment: 1)
        buffer.copyBytes(from: rest.prefix(count))
        rest = Data(rest.dropFirst(count))
        memory.append(buffer)
        return UnsafeRawBufferPointer(buffer)
    }
}
