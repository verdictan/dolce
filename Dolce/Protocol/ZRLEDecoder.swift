struct ZRLEDecoder {
    private static let tileSize = 64
    private static let largestTileHeader = 1 + 127 * 3

    static func inflatedLimit(width: Int, height: Int) -> Int {
        let tiles = ((width + tileSize - 1) / tileSize) * ((height + tileSize - 1) / tileSize)
        return width * height * 4 + tiles * largestTileHeader
    }

    private var next: UnsafePointer<UInt8>
    private let end: UnsafePointer<UInt8>
    private let palette: UnsafeMutablePointer<UInt32>

    static func decode(_ bytes: UnsafeRawBufferPointer, into store: FrameStore, rectangle: PixelRectangle) throws {
        guard let start = bytes.bindMemory(to: UInt8.self).baseAddress else { return }
        try withUnsafeTemporaryAllocation(of: UInt32.self, capacity: 128) { palette in
            palette.initialize(repeating: 0)
            var decoder = ZRLEDecoder(next: start, end: start + bytes.count, palette: palette.baseAddress!)
            for top in stride(from: 0, to: rectangle.height, by: tileSize) {
                for left in stride(from: 0, to: rectangle.width, by: tileSize) {
                    try decoder.decodeTile(
                        to: store.pixels + (rectangle.y + top) * store.columns + rectangle.x + left,
                        rowStride: store.columns,
                        width: min(tileSize, rectangle.width - left),
                        height: min(tileSize, rectangle.height - top)
                    )
                }
            }
        }
    }

    private mutating func decodeTile(
        to tile: UnsafeMutablePointer<UInt32>, rowStride: Int, width: Int, height: Int
    ) throws {
        let kind = Int(try readByte())
        switch kind {
        case 0:
            try require(width * height * 3)
            for row in 0..<height {
                let target = tile + row * rowStride
                for column in 0..<width { target[column] = loadPixel() }
            }
        case 1:
            try require(3)
            let color = loadPixel()
            for row in 0..<height { (tile + row * rowStride).update(repeating: color, count: width) }
        case 2...16:
            try readPalette(count: kind)
            let bits = kind == 2 ? 1 : kind <= 4 ? 2 : 4
            let rowBytes = (width * bits + 7) / 8
            try require(rowBytes * height)
            let mask = UInt8((1 << bits) - 1)
            for row in 0..<height {
                let target = tile + row * rowStride
                for column in 0..<width {
                    let bit = column * bits
                    target[column] = palette[Int(next[bit >> 3] >> (8 - bits - bit & 7) & mask)]
                }
                next += rowBytes
            }
        case 128:
            try fillRuns(tile, rowStride: rowStride, width: width, height: height) { decoder in
                try decoder.require(3)
                let color = decoder.loadPixel()
                return (color, try decoder.readRunLength())
            }
        case 130...255:
            try readPalette(count: kind - 128)
            try fillRuns(tile, rowStride: rowStride, width: width, height: height) { decoder in
                let index = Int(try decoder.readByte())
                let color = decoder.palette[index & 127]
                return (color, index < 128 ? 1 : try decoder.readRunLength())
            }
        default:
            throw RFBError.corruptData("tile type \(kind)")
        }
    }

    @inline(__always)
    private mutating func fillRuns(
        _ tile: UnsafeMutablePointer<UInt32>, rowStride: Int, width: Int, height: Int,
        nextRun: (inout ZRLEDecoder) throws -> (color: UInt32, length: Int)
    ) throws {
        var row = 0
        var column = 0
        var remaining = width * height
        while remaining > 0 {
            var (color, length) = try nextRun(&self)
            guard length <= remaining else { throw RFBError.corruptData("run length") }
            remaining -= length
            while length > 0 {
                let span = min(length, width - column)
                (tile + row * rowStride + column).update(repeating: color, count: span)
                length -= span
                column += span
                if column == width { column = 0; row += 1 }
            }
        }
    }

    private mutating func readPalette(count: Int) throws {
        try require(count * 3)
        for index in 0..<count { palette[index] = loadPixel() }
    }

    private mutating func readRunLength() throws -> Int {
        var length = 1
        var byte: UInt8
        repeat {
            byte = try readByte()
            length += Int(byte)
        } while byte == 255
        return length
    }

    @inline(__always)
    private func require(_ count: Int) throws {
        guard end - next >= count else { throw RFBError.corruptData("short tile") }
    }

    @inline(__always)
    private mutating func readByte() throws -> UInt8 {
        try require(1)
        defer { next += 1 }
        return next.pointee
    }

    @inline(__always)
    private mutating func loadPixel() -> UInt32 {
        defer { next += 3 }
        return UInt32(next[0]) | UInt32(next[1]) << 8 | UInt32(next[2]) << 16 | 0xFF00_0000
    }
}
