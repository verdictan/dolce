/// The master keys and stream numbers that one session uses for video or sound.
struct MediaLeg: Sendable {
    static let masterKeyLength = 46

    let toMac = randomKey()
    let fromMac = randomKey()
    let source = UInt32.random(in: 1 ... .max)

    private static func randomKey() -> [UInt8] {
        (0..<masterKeyLength).map { _ in UInt8.random(in: .min ... .max) }
    }
}
