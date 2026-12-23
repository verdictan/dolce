import Foundation
import zlib

enum Deflater {
    static func deflate(_ input: Data) throws -> Data {
        var size = compressBound(UInt(input.count))
        var output = Data(count: Int(size))
        let status = output.withUnsafeMutableBytes { target in
            input.withUnsafeBytes { source in
                compress(
                    target.bindMemory(to: UInt8.self).baseAddress!, &size,
                    source.bindMemory(to: UInt8.self).baseAddress!, UInt(input.count)
                )
            }
        }
        guard status == Z_OK else { throw RFBError.corruptData("compression, code \(status)") }
        return output.prefix(Int(size))
    }
}
