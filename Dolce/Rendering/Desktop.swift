import CoreVideo
import Metal

protocol Desktop: AnyObject, Sendable {
    /// The size of the Mac screen. The texture can be smaller.
    var width: Int { get }
    var height: Int { get }
    var texture: any MTLTexture { get }
    /// The time when the data of the newest picture arrived, in seconds of uptime.
    var arrival: Double { get }
    /// A picture for Picture in Picture. It does not use the GPU.
    func smallPicture() -> CVPixelBuffer?
}
