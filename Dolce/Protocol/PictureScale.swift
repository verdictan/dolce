import Foundation


/// The Mac can make its picture smaller before it sends it. Thus, the network carries only the pixels that the device can show.
struct PictureScale {
    private static let smallest = 0.5
    private static let smallestExact = 0.85
    private static let smallestReduction = 0.75
    private static let smallestIncrease = 1.02

    /// The full size of the Mac screen. The Mac expects pointer positions in this size.
    private(set) var desktop: (width: Int, height: Int)
    /// The scale of the pictures that arrive now.
    private(set) var current = 1.0
    private var requested = [1.0]

    init(width: Int, height: Int) { desktop = (width, height) }

    /// The result is nil if the Mac screen already fits.
    mutating func fit(width: Double, height: Double) -> Data? {
        let scale = Self.useful(min(width / Double(desktop.width), height / Double(desktop.height)))
        return scale == requested.last ? nil : request(scale)
    }

    /// The result is nil if a new picture would not be much better or much smaller.
    mutating func change(to wanted: Double) -> Data? {
        let (scale, last) = (Self.useful(wanted), requested.last!)
        guard scale > last * Self.smallestIncrease || scale < last * Self.smallestReduction else { return nil }
        return request(scale)
    }

    /// The Mac tells only the size of its new pictures. It can be the answer to a request, or a new Mac resolution.
    mutating func received(width: Int, height: Int) {
        if let answer = requested.firstIndex(where: { isDesktop(at: $0, width, height) }) {
            requested.removeFirst(answer)
        } else {
            let scale = requested.last!
            requested = [scale]
            desktop = (Int((Double(width) / scale).rounded()), Int((Double(height) / scale).rounded()))
        }
        current = requested[0]
    }

    private mutating func request(_ scale: Double) -> Data {
        requested.append(scale)
        return AppleMessage.pictureScale(scale)
    }

    private func isDesktop(at scale: Double, _ width: Int, _ height: Int) -> Bool {
        abs(Double(desktop.width) * scale - Double(width)) <= 1 && abs(Double(desktop.height) * scale - Double(height)) <= 1
    }

    private static func useful(_ scale: Double) -> Double { scale > smallestExact ? 1 : max(scale, smallest) }
}
