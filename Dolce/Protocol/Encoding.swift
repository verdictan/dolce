enum Encoding: Int32, CaseIterable {
    // The Mac uses the first pixel encoding for all rectangles.
    case zlib = 6
    case zrle = 16
    case raw = 0
    case pointerImage = 0x450
    case cursorShape = -239
    case cursorPosition = -232
    case desktopSize = -223
    case displayInfo = 0x44D
    case displayLayout = 0x451

    static let withDisplays = allCases
    static let usual = allCases.filter { $0 != .displayInfo && $0 != .displayLayout }
}
