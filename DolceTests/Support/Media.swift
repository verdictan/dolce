import CoreVideo
import Foundation
@testable import Dolce

/// Four gray 128 x 64 pictures from one HEVC stream. The first is a key frame. The full-range levels are in `levels`.
enum VideoFixture {
    static let levels: [UInt8] = [50, 100, 150, 200]
    static let parameterSets = [
        "QAEMAf//IWAAAAMAsAAAAwAAAwAePAk=", "QgEBIWAAAAMAsAAAAwAAAwAeoBAgQWc+SRIm/lxNgCA=", "RAHAJS8BMkA=",
    ].map { Data(base64Encoded: $0)!.bytes }
    static let images = [
        "AAAAFSYBrQ7AVfCtj+wleS92I6ooIJDR3A==", "AAAAFAIB4A78M6V/RvPI6V6FgnGixA7A",
        "AAAAFQIB4BTSw7Cbn032N4Il2c4TNUmCGA==", "AAAAFQIB4BzSw7Cbn032N4Il2c4TNUmCGA==",
    ].map { Array(Data(base64Encoded: $0)!.bytes.dropFirst(4)) }

    static func picture(_ index: Int) -> CodedPicture {
        CodedPicture(
            strip: index, order: UInt16(index), timestamp: 1,
            units: (index == 0 ? parameterSets : []) + [images[index]]
        )
    }
}

func makePacket(
    _ payload: [UInt8], sequence: UInt16 = 0, timestamp: UInt32 = 1, source: UInt32 = 1000, ends: Bool = true
) -> MediaPacket {
    // The test process owns this memory until it stops, because a packet does not own its payload.
    let memory = UnsafeMutableRawBufferPointer.allocate(byteCount: payload.count, alignment: 1)
    memory.copyBytes(from: payload)
    return MediaPacket(
        sequence: sequence, timestamp: timestamp, source: source, payloadType: 100, endsPicture: ends,
        payload: UnsafeRawBufferPointer(memory)
    )
}

func singleUnit(_ unit: [UInt8], order: UInt16) -> [UInt8] {
    unit.prefix(2) + [UInt8(order >> 8), UInt8(order & 0xFF)] + unit.dropFirst(2)
}

/// Encrypts packets as the Mac does.
final class MacMedia {
    let cipher: PacketCipher
    let payloadType: UInt8
    let source: UInt32
    private var sequences: [UInt32: UInt16] = [:]
    private var order: UInt16 = 0
    private var timestamp: UInt32 = 0

    init(masterKey: [UInt8], payloadType: UInt8, source: UInt32 = 1000) {
        cipher = PacketCipher(masterKey: masterKey, purpose: .media)
        self.payloadType = payloadType
        self.source = source
    }

    func skipPacket(strip: UInt32 = 0) { sequences[source + strip, default: 0] += 1 }

    func packet(_ payload: [UInt8], strip: UInt32 = 0, timestamp: UInt32 = 1, ends: Bool = true) -> Data {
        let sequence = sequences[source + strip, default: 0]
        sequences[source + strip] = sequence + 1
        return protect(payload, sequence: sequence, source: source + strip, timestamp: timestamp, ends: ends)
    }

    func protect(
        _ payload: [UInt8], sequence: UInt16, source: UInt32, timestamp: UInt32 = 1, ends: Bool = true,
        first: UInt8 = 0x80, extra: Data = Data(), rollover: UInt32 = 0
    ) -> Data {
        var data = Data([first, payloadType | (ends ? 0x80 : 0)])
        data.append(bigEndian: sequence)
        data.append(bigEndian: timestamp)
        data.append(bigEndian: source)
        data.append(extra)
        var body = payload
        body.withUnsafeMutableBytes { cipher.apply(to: $0, source: source, index: UInt64(rollover) << 16 | UInt64(sequence)) }
        data.append(contentsOf: body)
        let tag = data.withUnsafeBytes { cipher.tag($0, rollover: rollover) }
        return data + tag
    }

    /// All the strips of one frame.
    func frame() -> [Data] {
        timestamp += 400
        return VideoFixture.images.indices.flatMap { index -> [Data] in
            let units = VideoFixture.picture(index).units
            defer { order += 1 }
            return units.enumerated().map { position, unit in
                packet(
                    singleUnit(unit, order: order), strip: UInt32(index), timestamp: timestamp,
                    ends: position == units.count - 1
                )
            }
        }
    }
}

func makePixelBuffer(
    width: Int, height: Int, brightness: UInt8, format: OSType = kCVPixelFormatType_444YpCbCr8BiPlanarFullRange
) -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary
    CVPixelBufferCreate(nil, width, height, format, attributes, &buffer)
    CVPixelBufferLockBaseAddress(buffer!, [])
    for plane in 0..<CVPixelBufferGetPlaneCount(buffer!) {
        memset(
            CVPixelBufferGetBaseAddressOfPlane(buffer!, plane), plane == 0 ? Int32(brightness) : 128,
            CVPixelBufferGetBytesPerRowOfPlane(buffer!, plane) * CVPixelBufferGetHeightOfPlane(buffer!, plane)
        )
    }
    CVPixelBufferUnlockBaseAddress(buffer!, [])
    return buffer!
}
