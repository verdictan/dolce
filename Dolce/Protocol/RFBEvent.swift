enum RFBEvent: Sendable {
    case connected(name: String, any Desktop)
    case desktopReplaced(any Desktop)
    case framePresented
    case cursorShape(CursorShape)
    case cursorPosition(x: Int, y: Int)
    case clipboard(String)
    case ended(any Error)
}
