import Foundation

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

/// The same offer that the Apple viewer sends to AVConference on the Mac.
struct MediaOffer: Sendable {
    let video = MediaLeg()
    let sound = MediaLeg()
    private let session = UUID()

    private enum Mode: Int { case video = 7, sound = 8 }

    private static let highFrameRate: UInt32 = 1
    private static let withoutPointer: UInt32 = 4

    func message(for display: VirtualDisplay) throws -> Data {
        let soundOffer = try offer(.sound, soundDescription)
        let videoOffer = try offer(.video, videoDescription(display))
        var body = Data()
        body.append(bigEndian: UInt16(3))
        body.append(bigEndian: Self.highFrameRate | Self.withoutPointer)
        body.append(bigEndian: UInt16(soundOffer.count))
        body.append(bigEndian: UInt16(videoOffer.count))
        let secondDisplayOffer: UInt16 = 0
        body.append(bigEndian: secondDisplayOffer)
        body.append(bigEndian: UInt32(0))
        withUnsafeBytes(of: session.uuid) { body.append(contentsOf: $0) }
        body.append(contentsOf: sound.toMac + sound.fromMac)
        body.append(soundOffer)
        body.append(contentsOf: video.toMac + video.fromMac)
        body.append(videoOffer)
        var message = Data([0x1C, 0])
        message.append(bigEndian: UInt16(body.count))
        return message + body
    }

    private func offer(_ mode: Mode, _ description: ProtocolBuffer) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: [
            "avcMediaStreamOptionRemoteEndpointInfo": Self.endpoint.data,
            "avcMediaStreamNegotiatorMode": mode.rawValue,
            "avcMediaStreamNegotiatorMediaBlob": try Deflater.deflate(description.data),
            "avcMediaStreamOptionCallID": session.uuidString,
        ] as [String: Any], format: .binary, options: 0)
    }

    private static let endpoint = ProtocolBuffer {
        $0.add(1, 0)
        $0.add(2, 1)
        $0.add(3, "VirtualMac2,1")
        $0.add(4, "2215.5.1")
        $0.add(5, "25G83")
    }

    private var soundDescription: ProtocolBuffer {
        let acceptedPayloads: UInt64 = 0x5E7F
        return ProtocolBuffer {
            $0.add(1, 1)
            $0.add(2, 1)
            $0.add(3, ProtocolBuffer {
                $0.add(1, UInt64(sound.source))
                $0.add(2, 0)
                $0.add(3, 0)
                $0.add(4, acceptedPayloads)
                $0.add(5, 0)
                $0.add(6, 0)
            })
            Self.addCapabilities(Self.capabilities, trailer: 17_169_649_764_059_066_368, to: &$0)
        }
    }

    private func videoDescription(_ display: VirtualDisplay) -> ProtocolBuffer {
        var capabilities = Self.capabilities
        capabilities.insert(capabilities.remove(at: 4), at: 0)
        return ProtocolBuffer {
            $0.add(1, 1)
            $0.add(2, 1)
            $0.add(5, ProtocolBuffer {
                $0.add(1, UInt64(video.source))
                $0.add(2, 0)
                $0.add(3, Self.codec(
                    123, levels: [1, 2, 1, 2],
                    features: "FLS;MS:-1;LF:-1;LTR;CABAC;POS:0;EOD:1;HTS:2;RR:3;AR:4/3,5/8;XR:4/3,5/8;", 1
                ))
                $0.add(3, Self.codec(
                    UInt64(MediaReceiver.videoPayload), levels: [1, 2],
                    features: "FLS;LF:-1;POS:5;EOD:1;HTS:2;RR:3;POSE:4;AR:4/3,5/8;XR:4/3,5/8;", 14
                ))
                $0.add(4, UInt64(display.width))
                $0.add(5, UInt64(display.height))
                $0.add(6, UInt64(StripStream.stripCount))
                $0.add(7, 1)
                $0.add(8, 63)
                $0.add(9, 1)
                $0.add(12, 1)
            })
            Self.addCapabilities(capabilities, trailer: 17_169_649_764_516_085_760, to: &$0)
        }
    }

    private static func codec(_ payload: UInt64, levels: [UInt64], features: String, _ kind: UInt64) -> ProtocolBuffer {
        ProtocolBuffer {
            $0.add(1, payload)
            for level in levels {
                $0.add(2, ProtocolBuffer {
                    $0.add(1, 1)
                    $0.add(2, level)
                    $0.add(3, 50_115)
                    $0.add(4, 0)
                })
            }
            $0.add(3, features)
            $0.add(4, kind)
        }
    }

    private static let capabilities: [(UInt64, UInt64, UInt64?)] = [
        (1, 299, nil), (4074, 0, 16_384), (0, 75_000_000, 524_288), (0, 20_000_000, 98_304), (0, 40_000_000, 12_288),
        (0, 60_000_000, 262_144), (16, 4100, nil), (0, 100_000_000, 1_048_576), (4, 6500, nil), (0, 6_000_000, 131_072),
    ]

    private static func addCapabilities(
        _ capabilities: [(UInt64, UInt64, UInt64?)], trailer: UInt64, to buffer: inout ProtocolBuffer
    ) {
        buffer.add(6, "Viceroy 1.7.0")
        buffer.add(8, 0)
        for (kind, value, mask) in capabilities {
            buffer.add(9, ProtocolBuffer {
                $0.add(1, kind)
                $0.add(2, value)
                if let mask { $0.add(3, mask) }
            })
        }
        buffer.add(13, trailer)
        buffer.add(14, 2)
        buffer.add(16, 0)
    }
}

struct ProtocolBuffer {
    private(set) var data = Data()

    init(_ build: (inout Self) -> Void) { build(&self) }

    mutating func add(_ field: UInt64, _ value: UInt64) {
        appendNumber(field << 3)
        appendNumber(value)
    }

    mutating func add(_ field: UInt64, _ text: String) { add(field, Data(text.utf8)) }
    mutating func add(_ field: UInt64, _ message: ProtocolBuffer) { add(field, message.data) }

    private mutating func add(_ field: UInt64, _ bytes: Data) {
        appendNumber(field << 3 | 2)
        appendNumber(UInt64(bytes.count))
        data.append(bytes)
    }

    private mutating func appendNumber(_ number: UInt64) {
        var rest = number
        while rest >= 0x80 {
            data.append(UInt8(truncatingIfNeeded: rest) | 0x80)
            rest >>= 7
        }
        data.append(UInt8(rest))
    }
}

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
