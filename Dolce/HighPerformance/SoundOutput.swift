import AVFoundation

protocol SoundOutput: AnyObject {
    var isRunning: Bool { get }
    func start() throws
    func stop()
    func schedule(_ buffer: AVAudioPCMBuffer, completion: @escaping @Sendable () -> Void)
}

final class EngineOutput: SoundOutput {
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
        if usesAudioSession { try SoundSession.activate() } else { try SoundSession.begin() }
        usesAudioSession = true
        try engine.start()
        player.play()
    }

    func stop() {
        player.stop()
        engine.stop()
        guard usesAudioSession else { return }
        usesAudioSession = false
        SoundSession.end()
    }

    func schedule(_ buffer: AVAudioPCMBuffer, completion: @escaping @Sendable () -> Void) {
        player.scheduleBuffer(buffer, completionHandler: completion)
    }
}
