import AVFoundation
import Synchronization

/// All parts of the app that play or record share one audio session.
enum SoundSession {
    private static let users = Mutex((players: 0, recorders: 0))

    static func begin(records: Bool = false) throws {
        users.withLock { if records { $0.recorders += 1 } else { $0.players += 1 } }
        do {
            try activate()
        } catch {
            end(records: records)
            throw error
        }
    }

    static func activate() throws {
        try setCategory()
        try AVAudioSession.sharedInstance().setActive(true)
    }

    static func end(records: Bool = false) {
        let isLast = users.withLock { users in
            if records { users.recorders -= 1 } else { users.players -= 1 }
            return users == (0, 0)
        }
        if isLast {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } else if records {
            try? setCategory()
        }
    }

    private static func setCategory() throws {
        let isRecording = users.withLock { $0.recorders > 0 }
        let session = AVAudioSession.sharedInstance()
        if isRecording {
            try session.setCategory(.playAndRecord, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP])
        } else {
            try session.setCategory(.playback, options: .mixWithOthers)
        }
    }
}
