import Synchronization
import UIKit

/// iOS refuses drawing and video decoding while the app is in the background.
enum GraphicsAccess {
    private static let isInForeground = Mutex(true)
    private static let smallPictures = Mutex(0)
    static var isAllowed: Bool { isInForeground.withLock { $0 } }
    /// Picture in Picture needs the video in the background.
    static var canDecode: Bool { isAllowed || smallPictures.withLock { $0 > 0 } }

    static func beginSmallPicture() { smallPictures.withLock { $0 += 1 } }
    static func endSmallPicture() { smallPictures.withLock { $0 -= 1 } }

    @MainActor
    static func followApp() {
        for (name, isAllowed) in [
            (UIApplication.didEnterBackgroundNotification, false), (UIApplication.willEnterForegroundNotification, true),
        ] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                isInForeground.withLock { $0 = isAllowed }
            }
        }
    }
}
