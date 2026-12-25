import UIKit

/// Keeps the screen on while one or more windows show a session.
@MainActor
enum ScreenWake {
    private static var sessions: Set<RemoteSession.ID> = [] {
        didSet { UIApplication.shared.isIdleTimerDisabled = !sessions.isEmpty }
    }

    static func begin(_ session: RemoteSession.ID) { sessions.insert(session) }
    static func end(_ session: RemoteSession.ID) { sessions.remove(session) }
}
