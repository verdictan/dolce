import Foundation
import Network

/// You can call each function from all threads.
protocol RemoteClient: AnyObject, Sendable {
    func start()
    func stop()
    func send(_ message: Data)
    /// Returns when the network accepts the message.
    func deliver(_ message: Data) async
    /// The number of device pixels for each pixel of the Mac.
    func setPictureScale(_ scale: Double)
    /// The Mac shows its windows on a display of this size. Its physical screen goes blank.
    func setDisplay(_ display: VirtualDisplay)
    /// The answer is a `displays` event. A Mac that does not know the question sends no answer.
    func requestDisplays()
    /// Without an ID, the Mac shows all its displays side by side.
    func selectDisplay(_ id: MacDisplay.ID?)
    func sendPointer(x: Int, y: Int, buttons: PointerButtons)
    var interface: NWInterface.InterfaceType? { get }
}
