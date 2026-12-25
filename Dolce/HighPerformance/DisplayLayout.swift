/// One screen of the Mac.
struct MacDisplay: Identifiable, Equatable, Sendable {
    let id: UInt32
    let width: Int
    let height: Int
    let isMain: Bool
}

struct DisplayLayout {
    private static let headerSize = 20
    private static let entrySize = 56

    let size: VirtualDisplay
    let isVirtual: Bool
    let displays: [MacDisplay]

    init(_ payload: [UInt8]) throws {
        guard payload.count >= Self.headerSize else { throw RFBError.corruptData("display layout") }
        size = VirtualDisplay(
            width: Int(payload.bigEndian(at: 6, as: UInt16.self)), height: Int(payload.bigEndian(at: 8, as: UInt16.self))
        )
        isVirtual = payload.bigEndian(at: 14, as: UInt32.self) & 1 == 1
        let count = min(Int(payload.bigEndian(at: 18, as: UInt16.self)), (payload.count - Self.headerSize) / Self.entrySize)
        displays = (0..<count).map { MacDisplay(payload, at: Self.headerSize + $0 * Self.entrySize) }
    }
}

private extension MacDisplay {
    init(_ payload: [UInt8], at start: Int) {
        func side(_ offset: Int) -> Int { Int(payload.bigEndian(at: start + offset, as: Int16.self)) }
        id = payload.bigEndian(at: start + 16, as: UInt32.self)
        // The Mac writes the pixel edges in this order: top, left, bottom, right.
        height = side(32) - side(28)
        width = side(34) - side(30)
        isMain = payload.bigEndian(at: start + 36, as: UInt32.self) & 1 == 1
    }
}
