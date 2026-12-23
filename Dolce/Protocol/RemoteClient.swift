import Foundation

/// You can call each function from all threads.
protocol RemoteClient: AnyObject, Sendable {
    func start()
    func stop()
    func send(_ message: Data)
    /// Returns when the network accepts the message.
    func deliver(_ message: Data) async
    func sendPointer(x: Int, y: Int, buttons: PointerButtons)
}
