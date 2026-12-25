import UIKit

/// Keeps the controls and the keyboard out of the picture. All sizes are in points.
enum SessionLayout {
    /// The two parts of the keyboard on an iPhone in landscape. The picture is between them.
    struct KeyboardHalves: Equatable {
        var left: CGRect
        var right: CGRect
    }

    static let barHeight: CGFloat = 68
    static let sideWidth: CGFloat = 44
    private static let shortHeight: CGFloat = 500
    private static let largestHalf: CGFloat = 190
    private static let halfShare: CGFloat = 0.215
    private static let sideMargin: CGFloat = 12

    /// An iPhone in landscape has space for controls only at the sides.
    static func hasSideControls(in window: CGSize) -> Bool {
        window.width > window.height && window.height < shortHeight
    }

    static func keyboardHeight(width: CGFloat) -> CGFloat { width >= 700 ? 316 : 256 }

    static func keyboardHalves(in size: CGSize, insets: UIEdgeInsets) -> KeyboardHalves? {
        guard hasSideControls(in: size) else { return nil }
        let (start, end) = (max(insets.left, sideMargin), size.width - max(insets.right, sideMargin))
        let half = CGSize(width: min(largestHalf, (end - start) * halfShare), height: size.height - insets.bottom)
        return KeyboardHalves(
            left: CGRect(origin: CGPoint(x: start, y: 0), size: half),
            right: CGRect(origin: CGPoint(x: end - half.width, y: 0), size: half)
        )
    }

    static func pictureArea(in size: CGSize, insets: UIEdgeInsets, isKeyboardVisible: Bool) -> CGRect {
        if hasSideControls(in: size) {
            let halves = isKeyboardVisible ? keyboardHalves(in: size, insets: insets) : nil
            let start = halves?.left.maxX ?? insets.left
            let end = halves?.right.minX ?? size.width - insets.right - sideWidth
            return CGRect(x: start, y: 0, width: max(1, end - start), height: size.height)
        }
        let top = size.width > size.height ? 0 : insets.top
        let bottom = insets.bottom + (isKeyboardVisible ? keyboardHeight(width: size.width) : barHeight)
        return CGRect(x: 0, y: top, width: size.width, height: max(1, size.height - top - bottom))
    }

    /// iOS reports the inset of the camera housing on the two sides. Only one side has the housing.
    static func housingInsets(_ insets: UIEdgeInsets, in orientation: UIInterfaceOrientation) -> UIEdgeInsets {
        var result = insets
        switch orientation {
        case .landscapeRight: result.right = 0
        case .landscapeLeft: result.left = 0
        default: break
        }
        return result
    }
}
