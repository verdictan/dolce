import AVFoundation
import Synchronization

protocol SoundOutput: AnyObject {
    var isRunning: Bool { get }
    func start() throws
    func stop()
    func schedule(_ buffer: AVAudioPCMBuffer, completion: @escaping @Sendable () -> Void)
}

final class EngineOutput: SoundOutput {
    /// All sessions of the app share one audio session.
    private static let users = Mutex(0)
    private let engine: AVAudioEngine
    private var usesAudioSession = false
    private let player = AVAudioPlayerNode()

    var isRunning: Bool { engine.isRunning }

    init(format: AVAudioFormat, engine: AVAudioEngine = AVAudioEngine()) {
        self.engine = engine
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, options: .mixWithOthers)
        try session.setActive(true)
        if !usesAudioSession { Self.users.withLock { $0 += 1 } }
        usesAudioSession = true
        try engine.start()
        player.play()
    }

    func stop() {
        player.stop()
        engine.stop()
        guard usesAudioSession else { return }
        usesAudioSession = false
        let isLast = Self.users.withLock { users in
            users -= 1
            return users == 0
        }
        guard isLast else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func schedule(_ buffer: AVAudioPCMBuffer, completion: @escaping @Sendable () -> Void) {
        player.scheduleBuffer(buffer, completionHandler: completion)
    }
}
