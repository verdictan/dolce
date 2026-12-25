enum RFBEvent: Sendable {
    case connected(name: String, any Desktop)
    case desktopReplaced(any Desktop)
    case framePresented
    case videoStatistics(VideoStatistics)
    case cursorShape(CursorShape)
    case cursorPosition(x: Int, y: Int)
    case clipboard(Clipboard)
    case fileTransfer(UInt32, FileTransferUpdate)
    case displays([MacDisplay])
    /// Only the demo Mac tells that it reacted to a gesture.
    case practiced(GestureLesson)
    case ended(any Error)
}
