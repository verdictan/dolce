import Synchronization
import UIKit

/// iOS refuses drawing and video decoding while the app is in the background.
enum GraphicsAccess {
    private static let isInForeground = Mutex(true)
    static var isAllowed: Bool { isInForeground.withLock { $0 } }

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
