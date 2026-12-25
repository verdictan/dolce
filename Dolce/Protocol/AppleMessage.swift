import Foundation

/// Only a Mac can read these messages.
enum AppleMessage {
    static let miscellaneousStatus: UInt8 = 0x14
    static let pasteboard: UInt8 = 0x1F
    static let drag: UInt8 = 0x20
    static let fileCopy: UInt8 = 0x22
    static let pasteboardChangedStatus: UInt16 = 2

    static let viewerInfo: Data = {
        let handledMessages: [UInt8] = [0, 2, 3, miscellaneousStatus, pasteboard, fileCopy]
        var data = Data([0x21, 0])
        data.append(bigEndian: UInt16(62))
        data.append(bigEndian: UInt16(1))
        for value: UInt32 in [2, 6, 1, 0, 26, 6, 2] { data.append(bigEndian: value) }
        var bitmap = [UInt8](repeating: 0, count: 32)
        for message in handledMessages { bitmap[Int(message / 8)] |= 0x80 >> (message % 8) }
        return data + bitmap
    }()

    static let controlMode = Data([0x0A, 0, 0, 1])
    static let watchPasteboard = Data([0x15, 0, 0, 1, 0, 0, 0, 0])
    static let fetchPasteboard = Data([0x0B, 0, 0, 0, 0, 0, 0, 0])

    static func pictureScale(_ scale: Double) -> Data {
        var data = Data([8, 0])
        data.append(bigEndian: scale.bitPattern)
        return data
    }

    static func selectDisplay(_ id: MacDisplay.ID?) -> Data {
        var data = Data([0x0D, id == nil ? 1 : 0, 0, 0])
        data.append(bigEndian: id ?? 0)
        return data
    }

    static func pushUpdates(of area: PixelRectangle, everyMicroseconds interval: UInt32) -> Data {
        var data = Data([9, 0])
        data.append(bigEndian: UInt16(1))
        data.append(bigEndian: interval)
        data.append(area)
        return data
    }

    /// Positive distances move the content right and down.
    static func scroll(x: Int, y: Int, at point: (x: Int, y: Int), phase: ScrollPhase) -> Data {
        let pointsPerLine = 10
        let isContinuous: UInt32 = 2
        let axes = [x, y, 0]
        var data = Data([0x17, 0])
        for value: UInt16 in [54, 1, 11] { data.append(bigEndian: value) }
        for axis in axes { data.append(bigEndian: Int16(clamping: axis / pointsPerLine)) }
        for axis in axes { data.append(bigEndian: Int32(clamping: axis * 65536 / pointsPerLine)) }
        for axis in axes { data.append(bigEndian: Int32(clamping: axis)) }
        for value: UInt32 in [phase.rawValue, 0, 0, isContinuous] { data.append(bigEndian: value) }
        data.append(bigEndian: UInt16(clamping: point.x))
        data.append(bigEndian: UInt16(clamping: point.y))
        return data
    }

    static func clipboard(_ clipboard: Clipboard) -> Data {
        let archive = PasteboardArchive.encode(clipboard)
        let compressed = Deflater.deflate(archive)
        var data = Data([pasteboard, 0, 0, 0, 0, 0, 0, 0])
        data.append(bigEndian: UInt32(archive.count))
        data.append(bigEndian: UInt32(compressed.count))
        return data + compressed
    }
}
