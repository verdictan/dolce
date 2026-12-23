import UIKit

/// Keeps the controls out of the picture. All sizes are in points.
enum SessionLayout {
    static let barHeight: CGFloat = 68
    static let keyRowHeight: CGFloat = 60
    static let sideWidth: CGFloat = 44
    private static let shortHeight: CGFloat = 500

    /// An iPhone in landscape has space for controls only at the sides.
    static func hasSideControls(in window: CGSize) -> Bool {
        window.width > window.height && window.height < shortHeight
    }

    static func pictureArea(in size: CGSize, insets: UIEdgeInsets, isKeyboardVisible: Bool) -> CGRect {
        let top = size.width > size.height ? 0 : insets.top
        func area(side: CGFloat, bottom: CGFloat) -> CGRect {
            CGRect(x: side, y: top, width: max(1, size.width - 2 * side), height: max(1, size.height - top - bottom))
        }
        let side = max(insets.left, insets.right)
        if isKeyboardVisible { return area(side: side, bottom: insets.bottom + keyRowHeight) }
        if hasSideControls(in: size) { return area(side: side + sideWidth, bottom: 0) }
        return area(side: 0, bottom: insets.bottom + barHeight)
    }

    /// The size of the picture area when the window is in landscape.
    static func landscapePicture(in window: CGSize, insets: UIEdgeInsets) -> CGSize {
        let (long, short) = (max(window.width, window.height), min(window.width, window.height))
        guard short < shortHeight else { return CGSize(width: long, height: short - insets.bottom - barHeight) }
        let side = max(insets.top, insets.left, insets.right) + sideWidth
        return CGSize(width: long - 2 * side, height: short)
    }
}
