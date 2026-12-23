import Metal

protocol Desktop: AnyObject, Sendable {
    var width: Int { get }
    var height: Int { get }
    var texture: any MTLTexture { get }
}
