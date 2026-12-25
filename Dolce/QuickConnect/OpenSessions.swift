import UIKit

/// The sessions in all windows. A second session with the same Mac would stop the first one.
@MainActor
final class OpenSessions {
    static let shared = OpenSessions()

    private var sessions: [RemoteSession] = []

    func begin(_ session: RemoteSession) { sessions.append(session) }
    func end(_ session: RemoteSession) { sessions.removeAll { $0 === session } }

    /// The result is false if no other window shows this Mac.
    func showWindow(of id: SavedMac.ID, except own: RemoteSession?) -> Bool {
        guard UIApplication.shared.supportsMultipleScenes, own?.mac.id != id,
              let other = sessions.first(where: { $0.mac.id == id }) else { return false }
        if let scene = other.display?.window?.windowScene?.session {
            UIApplication.shared.activateSceneSession(for: UISceneSessionActivationRequest(session: scene))
        }
        return true
    }
}
