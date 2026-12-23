struct DisplayLayout {
    let size: VirtualDisplay
    let isVirtual: Bool

    init(_ payload: [UInt8]) throws {
        guard payload.count >= 20 else { throw RFBError.corruptData("display layout") }
        size = VirtualDisplay(
            width: Int(payload.bigEndian(at: 6, as: UInt16.self)), height: Int(payload.bigEndian(at: 8, as: UInt16.self))
        )
        isVirtual = payload.bigEndian(at: 14, as: UInt32.self) & 1 == 1
    }
}
