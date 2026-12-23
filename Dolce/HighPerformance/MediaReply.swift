enum MediaReply {
    case ports(sound: UInt16, video: UInt16)
    case answer
    case failure(type: UInt32, code: UInt32)
    case unknown

    init(_ body: [UInt8]) throws {
        guard body.count >= 8 else { throw RFBError.corruptData("media reply") }
        switch body.bigEndian(at: 0, as: UInt16.self) {
        case 1 where body.count >= 36: self = .ports(sound: body.bigEndian(at: 8), video: body.bigEndian(at: 14))
        case 2: self = .answer
        case 3 where body.count >= 16: self = .failure(type: body.bigEndian(at: 8), code: body.bigEndian(at: 12))
        default: self = .unknown
        }
    }
}
