import Foundation
import zlib

final class Inflater {
    // zlib keeps a pointer back to its stream, so the stream must not move.
    private let stream = UnsafeMutablePointer<z_stream>.allocate(capacity: 1)
    private var output = UnsafeMutableRawPointer.allocate(byteCount: 1 << 20, alignment: 16)
    private var capacity = 1 << 20
    private var outputSize = 0

    init() {
        stream.initialize(to: z_stream())
        let status = inflateInit_(stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        precondition(status == Z_OK)
    }

    deinit {
        inflateEnd(stream)
        stream.deallocate()
        output.deallocate()
    }

    /// Decompresses the bytes while they arrive. The result stays valid until the next call.
    func inflate(_ length: Int, from source: ByteStream, limit: Int) throws -> UnsafeRawBufferPointer {
        begin(limit: limit)
        var remaining = length
        while remaining > 0 {
            let input = try source.readAvailable(atMost: remaining)
            remaining -= input.count
            try add(input)
        }
        return result
    }

    /// The input continues the same compressed stream. The result stays valid until the next call.
    func inflate(_ input: UnsafeRawBufferPointer, limit: Int) throws -> UnsafeRawBufferPointer {
        begin(limit: limit)
        if !input.isEmpty { try add(input) }
        return result
    }

    private func begin(limit: Int) {
        let needed = limit + 1
        if needed > capacity {
            output.deallocate()
            output = .allocate(byteCount: needed, alignment: 16)
            capacity = needed
        }
        stream.pointee.next_out = output.assumingMemoryBound(to: UInt8.self)
        stream.pointee.avail_out = UInt32(needed)
        outputSize = needed
    }

    private func add(_ input: UnsafeRawBufferPointer) throws {
        stream.pointee.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
        stream.pointee.avail_in = UInt32(input.count)
        let status = zlib.inflate(stream, Z_SYNC_FLUSH)
        guard status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR,
              stream.pointee.avail_in == 0, stream.pointee.avail_out > 0
        else { throw RFBError.corruptData("compressed data, code \(status)") }
    }

    private var result: UnsafeRawBufferPointer {
        UnsafeRawBufferPointer(start: output, count: outputSize - Int(stream.pointee.avail_out))
    }

    static func inflate(_ input: UnsafeRawBufferPointer, size: Int) throws -> [UInt8] {
        guard size > 0 else { return [] }
        var stream = z_stream()
        let status = inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        precondition(status == Z_OK)
        defer { inflateEnd(&stream) }
        stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
        stream.avail_in = UInt32(input.count)
        return try [UInt8](unsafeUninitializedCapacity: size) { output, count in
            stream.next_out = output.baseAddress
            stream.avail_out = UInt32(size)
            let status = zlib.inflate(&stream, Z_SYNC_FLUSH)
            count = size - Int(stream.avail_out)
            guard status == Z_OK || status == Z_STREAM_END, count == size else {
                throw RFBError.corruptData("compressed data, code \(status)")
            }
        }
    }
}
