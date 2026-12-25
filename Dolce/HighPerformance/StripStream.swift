/// Puts the pictures of all strips in the sequence for the decoder. All strips are one HEVC stream. Thus, a loss in one strip stops all strips.
struct StripStream {
    static let stripCount = 4

    /// `ended` is the order of a picture that arrived, but that the decoder cannot use.
    enum Result { case incomplete, picture(CodedPicture), lost(ended: UInt16?) }

    /// The source numbers of the strips increase from this number.
    private(set) var source: UInt32?
    private var strips: [PictureAssembler] = []
    private var nextOrder: UInt16?
    private var missingKeyFrameStrips: Set<Int> = []

    var isIntact: Bool { nextOrder != nil && missingKeyFrameStrips.isEmpty }

    mutating func add(_ packet: MediaPacket) -> Result {
        let strip = strip(of: packet)
        let result = strips[strip].add(packet)
        if result.hasGap { nextOrder = nil }
        guard let picture = result.picture else {
            let isLost = result.hasGap || result.damagedOrder != nil
            return isLost ? .lost(ended: result.damagedOrder) : .incomplete
        }
        if picture.isKeyFrame {
            missingKeyFrameStrips = Set(1..<Self.stripCount)
        } else if picture.order == nextOrder {
            missingKeyFrameStrips.remove(strip)
        } else {
            nextOrder = nil
            return .lost(ended: picture.order)
        }
        nextOrder = picture.order &+ 1
        return .picture(picture)
    }

    mutating func waitForKeyFrame() { nextOrder = nil }

    private mutating func strip(of packet: MediaPacket) -> Int {
        if let source, packet.source &- source < Self.stripCount { return Int(packet.source &- source) }
        self = Self()
        source = packet.source
        strips = (0..<Self.stripCount).map(PictureAssembler.init)
        return 0
    }
}
