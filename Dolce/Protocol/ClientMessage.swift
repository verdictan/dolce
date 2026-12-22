import Foundation

enum Encoding: Int32 {
    case zlib = 6
    case zrle = 16
    case raw = 0
    /// Apple's own encoding: zlib over big-endian 5-5-5 pixels.
    case zlibRGB555 = 1002
    case cursorShape = -239
    case cursorPosition = -232
    case desktopSize = -223

    /// The Mac uses the first pixel encoding for every rectangle.
    static let exactColor: [Encoding] = [.zlib, .zrle, .raw, .cursorShape, .cursorPosition, .desktopSize]
    static let reducedColor: [Encoding] = [.zlibRGB555] + exactColor
}

enum ClientMessage {
    static let bgra32PixelFormat = Data([
        0, 0, 0, 0,
        32, 24, 0, 1,
        0, 255, 0, 255, 0, 255,
        16, 8, 0,
        0, 0, 0,
    ])

    static func encodings(_ encodings: [Encoding]) -> Data {
        var data = Data([2, 0])
        data.append(bigEndian: UInt16(encodings.count))
        for encoding in encodings { data.append(bigEndian: encoding.rawValue) }
        return data
    }

    static func updateRequest(_ area: PixelRectangle) -> Data {
        let isIncremental: UInt8 = 0
        var data = Data([3, isIncremental])
        data.append(area)
        return data
    }

    /// Apple's own message. A Mac answers normal requests for a physical display late, but pushes at once.
    static func pushUpdates(of area: PixelRectangle) -> Data {
        let version: UInt16 = 1
        let intervalInMicroseconds: UInt32 = 0
        var data = Data([9, 0])
        data.append(bigEndian: version)
        data.append(bigEndian: intervalInMicroseconds)
        data.append(area)
        return data
    }

    static func key(_ keysym: UInt32, isDown: Bool) -> Data {
        var data = Data([4, isDown ? 1 : 0, 0, 0])
        data.append(bigEndian: keysym)
        return data
    }

    static func pointer(x: Int, y: Int, buttons: PointerButtons) -> Data {
        var data = Data([5, buttons.rawValue])
        data.append(bigEndian: UInt16(clamping: x))
        data.append(bigEndian: UInt16(clamping: y))
        return data
    }

    static func clipboard(_ text: String) -> Data {
        let body = text.data(using: .isoLatin1, allowLossyConversion: true) ?? Data()
        var data = Data([6, 0, 0, 0])
        data.append(bigEndian: UInt32(body.count))
        data.append(body)
        return data
    }
}

struct PointerButtons: OptionSet, Sendable {
    let rawValue: UInt8
    static let left = Self(rawValue: 1)
    static let middle = Self(rawValue: 2)
    static let right = Self(rawValue: 4)
    static let scrollUp = Self(rawValue: 8)
    static let scrollDown = Self(rawValue: 16)
    static let scrollLeft = Self(rawValue: 32)
    static let scrollRight = Self(rawValue: 64)
}

private extension Data {
    mutating func append(_ area: PixelRectangle) {
        for value in [area.x, area.y, area.width, area.height] { append(bigEndian: UInt16(value)) }
    }

    mutating func append<T: FixedWidthInteger>(bigEndian value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
