import Foundation

enum Encoding: Int32 {
    case zlib = 6
    case zrle = 16
    case raw = 0
    /// An Apple encoding: zlib data with big-endian 5-5-5 pixels.
    case zlibRGB555 = 1002
    case cursorShape = -239
    case cursorPosition = -232
    case desktopSize = -223

    /// The Mac uses the first pixel encoding for all rectangles.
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

    static func encodings<E: RawRepresentable<Int32>>(_ encodings: [E]) -> Data {
        var data = Data([2, 0])
        data.append(bigEndian: UInt16(encodings.count))
        for encoding in encodings { data.append(bigEndian: encoding.rawValue) }
        return data
    }

    static func updateRequest(_ area: PixelRectangle, onlyChanges: Bool = false) -> Data {
        var data = Data([3, onlyChanges ? 1 : 0])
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
}

struct PointerButtons: OptionSet, Sendable {
    let rawValue: UInt8
    static let left = Self(rawValue: 1)
    static let middle = Self(rawValue: 2)
    static let right = Self(rawValue: 4)

    /// In the Apple dialect, the Mac reads the middle bit as the right bit, and the right bit as the middle bit.
    var inAppleOrder: Self {
        var swapped = subtracting([.middle, .right])
        if contains(.middle) { swapped.insert(.right) }
        if contains(.right) { swapped.insert(.middle) }
        return swapped
    }
}
