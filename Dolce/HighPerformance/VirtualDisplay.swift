import CoreGraphics
import Foundation

/// The display that the Mac creates for a High Performance session.
struct VirtualDisplay: Equatable, Sendable {
    /// Two Mac pixels for each point, horizontally and vertically.
    static let density = 2

    private static let largest = Self(width: 3840, height: 2160)
    private static let presets = [
        Self(width: 2880, height: 1800), largest, Self(width: 2880, height: 1620), Self(width: 2624, height: 1696),
    ]
    private static let dynamicResolution: UInt32 = 1
    /// Without this flag the Mac limits the display to 60 Hz.
    private static let freeRefreshRate: UInt32 = 2
    private static let minimumPoints = CGSize(width: 800, height: 600)
    private static let millimetresPerPixel = 25.4 / 264

    var width: Int
    var height: Int

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// Uses the exact pixels of the screen if the Mac permits that size.
    init(fitting screen: CGSize) {
        let (long, short) = (max(screen.width, screen.height), min(screen.width, screen.height))
        let minimum = CGSize(
            width: Self.minimumPoints.width * CGFloat(Self.density),
            height: Self.minimumPoints.height * CGFloat(Self.density)
        )
        let growth = max(1, minimum.width / long, minimum.height / short)
        let reduction = min(1, CGFloat(Self.largest.width) / (long * growth), CGFloat(Self.largest.height) / (short * growth))
        func even(_ value: CGFloat) -> Int { Int((value * growth * reduction / 2).rounded()) * 2 }
        // If this remainder is 2, the strips from the Mac are two rows too short.
        let height = even(short)
        self.init(width: even(long), height: height % 64 == 2 ? height - 2 : height)
    }

    func configurationMessage(refreshRate: Int) -> Data {
        let modes = [self] + Self.presets
        let largest = Self(width: modes.map(\.width).max()!, height: modes.map(\.height).max()!)

        var descriptor = Data("Screen Sharing Virtual Display".utf8)
        descriptor.append(Data(count: 120 - descriptor.count))
        descriptor.append(bigEndian: Self.dynamicResolution | Self.freeRefreshRate)
        descriptor.append(bigEndian: UInt32(0))
        for side in [largest.width, largest.height] {
            descriptor.append(bigEndian: Float(Double(side) * Self.millimetresPerPixel).bitPattern)
        }
        for side in [largest.width, largest.height] { descriptor.append(bigEndian: UInt32(side)) }
        let (currentMode, preferredMode): (UInt16, UInt16) = (0, 0)
        descriptor.append(bigEndian: currentMode)
        descriptor.append(bigEndian: preferredMode)
        let rotations: UInt32 = 7
        descriptor.append(bigEndian: rotations)
        descriptor.append(bigEndian: UInt16(modes.count))
        for mode in modes {
            for side in [mode.width, mode.height, mode.width / Self.density, mode.height / Self.density] {
                descriptor.append(bigEndian: UInt32(side))
            }
            descriptor.append(bigEndian: Double(refreshRate).bitPattern)
            descriptor.append(bigEndian: UInt32(0))
        }

        var body = Data()
        let (version, displayCount): (UInt16, UInt16) = (1, 1)
        body.append(bigEndian: version)
        body.append(bigEndian: displayCount)
        body.append(bigEndian: UInt32(0))
        body.append(bigEndian: UInt16(descriptor.count + 2))
        body.append(descriptor)

        var message = Data([0x1D, 0])
        message.append(bigEndian: UInt16(body.count))
        return message + body
    }
}

struct DisplayLayout {
    let size: VirtualDisplay
    let isVirtual: Bool

    init(_ payload: [UInt8]) throws {
        guard payload.count >= 20 else { throw RFBError.corruptData("display layout") }
        size = VirtualDisplay(
            width: Int(payload.bigEndian(at: 6, as: UInt16.self)), height: Int(payload.bigEndian(at: 8, as: UInt16.self))
        )
        isVirtual = payload.bigEndian(at: 14, as: UInt32.self) & 1 == 1
    }
}
