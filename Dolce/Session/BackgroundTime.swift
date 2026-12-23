import UIKit

/// Asks iOS to let the app run after the person leaves it. iOS gives approximately 30 seconds.
@MainActor
final class BackgroundTime {
    /// iOS stops the app 0.2 seconds after its warning. Thus, the connection must end before the warning.
    private static let reserve: TimeInterval = 3
    /// The network needs a moment to tell the Mac that the connection ends.
    private static let closingTime: Duration = .milliseconds(500)
    private var identifier = UIBackgroundTaskIdentifier.invalid
    private var watch: Task<Void, Never>?

    func begin(onEnd: @escaping @MainActor () -> Void) {
        end()
        identifier = UIApplication.shared.beginBackgroundTask(withName: "Mac connection") { [self] in
            onEnd()
            end()
        }
        guard identifier != .invalid else { return onEnd() }
        watch = Task { [self] in
            // The time has no limit while a different window of the app is open.
            while UIApplication.shared.backgroundTimeRemaining > Self.reserve {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            onEnd()
            try? await Task.sleep(for: Self.closingTime)
            if !Task.isCancelled { end() }
        }
    }

    func end() {
        watch?.cancel()
        watch = nil
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
