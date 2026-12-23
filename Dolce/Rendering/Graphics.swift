import Metal

struct Graphics: @unchecked Sendable {
    static let shared = Graphics()
    static let textureSides = 1...16384
    let device: any MTLDevice
    let queue: any MTLCommandQueue

    private init() {
        device = MTLCreateSystemDefaultDevice()!
        queue = device.makeCommandQueue()!
    }
}
