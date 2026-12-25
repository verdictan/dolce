import CoreGraphics

struct CursorShape: Sendable {
    var width: Int
    var height: Int
    var hotspotX: Int
    var hotspotY: Int
    var desktopPixelsPerPixel: CGFloat = 1
    var pixelsPerPoint: CGFloat = 1
    var premultipliedBGRA: [UInt32]
}

extension CursorShape {
    /// The Mac does not tell which text field is active. It shows this pointer above text: a thin line with wide ends.
    var isTextPointer: Bool {
        let spans = (0..<height).compactMap { row -> Int? in
            let visible = (0..<width).filter { premultipliedBGRA[row * width + $0] >> 24 > 127 }
            guard let first = visible.first, let last = visible.last else { return nil }
            return last - first + 1
        }
        guard spans.count >= 10 else { return false }
        let end = spans.count / 5
        let line = spans[spans.count / 4..<spans.count * 3 / 4]
        let lineWidth = line.sorted()[line.count / 2]
        let isStraight = line.filter { abs($0 - lineWidth) <= 1 }.count * 5 >= line.count * 4
        let hasWideEnds = [spans.prefix(end), spans.suffix(end)].allSatisfy { $0.max()! * 2 >= lineWidth * 3 }
        return isStraight && hasWideEnds && lineWidth * 4 <= spans.count
    }
}
