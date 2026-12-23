import Foundation
import zlib

enum Deflater {
    static func deflate(_ input: Data) -> Data {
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
        precondition(status == Z_OK)
        return output.prefix(Int(size))
    }
}
