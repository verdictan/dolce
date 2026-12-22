import Foundation

enum Encoding: Int32, CaseIterable {
    case zrle = 16
    case zlib = 6
    case raw = 0
    case cursorShape = -239
    case cursorPosition = -232
    case desktopSize = -223
}

enum ClientMessage {
    static let bgra32PixelFormat = Data([
        0, 0, 0, 0,
        32, 24, 0, 1,
        0, 255, 0, 255, 0, 255,
        16, 8, 0,
        0, 0, 0,
    ])

    static var encodings: Data {
        var data = Data([2, 0])
        data.append(bigEndian: UInt16(Encoding.allCases.count))
        for encoding in Encoding.allCases { data.append(bigEndian: encoding.rawValue) }
        return data
    }

    static func updateRequest(incremental: Bool, width: Int, height: Int) -> Data {
        var data = Data([3, incremental ? 1 : 0, 0, 0, 0, 0])
        data.append(bigEndian: UInt16(width))
        data.append(bigEndian: UInt16(height))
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
    mutating func append<T: FixedWidthInteger>(bigEndian value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
