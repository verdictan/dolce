struct MediaPacket {
    var sequence: UInt16
    var timestamp: UInt32
    var source: UInt32
    var payloadType: UInt8
    var endsPicture: Bool
    var payload: UnsafeRawBufferPointer
}
