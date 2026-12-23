import CoreGraphics
import Foundation

enum RFBEvent: Sendable {
    case connected(name: String, any Desktop)
    case desktopReplaced(any Desktop)
    case framePresented
    case cursorShape(CursorShape)
    case cursorPosition(x: Int, y: Int)
    case clipboard(String)
    case ended(any Error)
}

/// You can call each function from all threads.
protocol RemoteClient: AnyObject, Sendable {
    func start()
    func stop()
    func send(_ message: Data)
    func sendPointer(x: Int, y: Int, buttons: PointerButtons)
}
