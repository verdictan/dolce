import CoreMedia
import Foundation
import VideoToolbox

final class VideoDecoder {
    private var session: VTDecompressionSession?
    private var format: CMFormatDescription?
    private var parameterSets: [[UInt8]] = []

    deinit { if let session { VTDecompressionSessionInvalidate(session) } }

    /// `completion` runs on a VideoToolbox thread. It gets nil if VideoToolbox cannot decode the picture.
    func decode(_ picture: CodedPicture, completion: @escaping @Sendable (CVPixelBuffer?) -> Void) throws {
        let sets = picture.parameterSets
        if sets.count == CodedPicture.ParameterSet.allCases.count, sets != parameterSets { try open(sets) }
        guard let session, let format, let sample = Self.sample(picture, format) else { return completion(nil) }
        let interval = Profiling.signposter.beginInterval("Decode")
        let status = VTDecompressionSessionDecodeFrame(
            session, sampleBuffer: sample, flags: ._EnableAsynchronousDecompression, infoFlagsOut: nil
        ) { status, _, image, _, _ in
            Profiling.signposter.endInterval("Decode", interval)
            completion(status == noErr ? image : nil)
        }
        if status != noErr {
            Profiling.signposter.endInterval("Decode", interval)
            completion(nil)
        }
    }

    private func open(_ sets: [[UInt8]]) throws {
        var format: CMFormatDescription?
        let storage = sets.map { set in
            let copy = UnsafeMutablePointer<UInt8>.allocate(capacity: set.count)
            copy.initialize(from: set, count: set.count)
            return UnsafePointer(copy)
        }
        defer { storage.forEach { $0.deallocate() } }
        var status = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
            allocator: nil, parameterSetCount: sets.count, parameterSetPointers: storage,
            parameterSetSizes: sets.map(\.count), nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &format
        )
        guard status == noErr, let format else { throw RFBError.videoUndecodable(status) }

        let output: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_444YpCbCr8BiPlanarFullRange,
            kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var created: VTDecompressionSession?
        status = VTDecompressionSessionCreate(
            allocator: nil, formatDescription: format, decoderSpecification: nil,
            imageBufferAttributes: output as CFDictionary, outputCallback: nil, decompressionSessionOut: &created
        )
        guard status == noErr, let created else { throw RFBError.videoUndecodable(status) }
        VTSessionSetProperty(created, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        if let session { VTDecompressionSessionInvalidate(session) }
        session = created
        self.format = format
        parameterSets = sets
    }

    private static func sample(_ picture: CodedPicture, _ format: CMFormatDescription) -> CMSampleBuffer? {
        let units = picture.imageUnits
        let size = units.reduce(0) { $0 + 4 + $1.count }
        var block: CMBlockBuffer?
        guard size > 0, CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        ) == noErr, let block else { return nil }
        var offset = 0
        for unit in units {
            var length = UInt32(unit.count).bigEndian
            CMBlockBufferReplaceDataBytes(with: &length, blockBuffer: block, offsetIntoDestination: offset, dataLength: 4)
            CMBlockBufferReplaceDataBytes(
                with: unit, blockBuffer: block, offsetIntoDestination: offset + 4, dataLength: unit.count
            )
            offset += 4 + unit.count
        }
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: [size],
            sampleBufferOut: &sample
        )
        return sample
    }
}
