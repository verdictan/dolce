import Foundation

protocol ByteReader: AnyObject {
    /// The returned bytes stay valid until the next read.
    func read(_ count: Int) throws -> UnsafeRawBufferPointer
}

extension ByteReader {
    func readUInt8() throws -> UInt8 { try read(1)[0] }
    func readUInt16() throws -> UInt16 { try read(2).bigEndian(at: 0) }
    func readUInt32() throws -> UInt32 { try read(4).bigEndian(at: 0) }
    func readInt32() throws -> Int32 { try read(4).bigEndian(at: 0) }
    func readBytes(_ count: Int) throws -> [UInt8] { Array(try read(count)) }

    func skip(_ count: Int) throws {
        var remaining = count
        while remaining > 0 {
            let step = min(remaining, 1 << 16)
            _ = try read(step)
            remaining -= step
        }
    }
}

extension UnsafeRawBufferPointer {
    func bigEndian<T: FixedWidthInteger>(at offset: Int, as type: T.Type = T.self) -> T {
        T(bigEndian: loadUnaligned(fromByteOffset: offset, as: T.self))
    }
}

extension [UInt8] {
    func bigEndian<T: FixedWidthInteger>(at offset: Int, as type: T.Type = T.self) -> T {
        withUnsafeBytes { $0.bigEndian(at: offset) }
    }
}

extension Data {
    mutating func append<T: FixedWidthInteger>(bigEndian value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    mutating func append(_ area: PixelRectangle) {
        for value in [area.x, area.y, area.width, area.height] { append(bigEndian: UInt16(value)) }
    }
}
