import Metal

protocol Desktop: AnyObject, Sendable {
    /// The size of the Mac screen. The texture can be smaller.
    var width: Int { get }
    var height: Int { get }
    var texture: any MTLTexture { get }
}
