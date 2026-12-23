import UIKit

/// Keeps the screen on while one or more windows show a session.
@MainActor
enum ScreenWake {
    private static var sessions = 0 {
        didSet { UIApplication.shared.isIdleTimerDisabled = sessions > 0 }
    }

    static func begin() { sessions += 1 }
    static func end() { sessions -= 1 }
}
