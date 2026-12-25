import Network
import Observation

/// The numbers that show how well a session works.
@MainActor
@Observable
final class SessionMeasurements {
    private(set) var secondsToFirstPicture: Double?
    private(set) var framesPerSecond = 0.0
    /// The time from the arrival of a picture to its appearance on the screen. It is the average of one interval.
    private(set) var pictureDelay: Double?
    private(set) var video: VideoStatistics?
    private(set) var pictureRepairs = 0
    private(set) var reconnections = 0
    private(set) var interface: NWInterface.InterfaceType?

    /// The times from a key to the next picture. If other content moves on the Mac, that picture can come before the text.
    private(set) var keyDelays: [Double] = []
    var typicalKeyDelay: Double? { keyDelays.isEmpty ? nil : keyDelays.sorted()[keyDelays.count / 2] }

    private static let keyCount = 100
    private static let longestKeyWait = 2.0
    @ObservationIgnored private var pressedKey: Double?
    @ObservationIgnored private var start: ContinuousClock.Instant?
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var delays = (sum: 0.0, count: 0)
    @ObservationIgnored private var sample: (frames: Int, time: ContinuousClock.Instant)?

    /// A change to Standard mode continues the same wait.
    func connectionBegan(at time: ContinuousClock.Instant) {
        if start == nil { start = time }
        video = nil
    }

    func pictureArrived(at time: ContinuousClock.Instant, through interface: NWInterface.InterfaceType?) -> Double? {
        self.interface = interface
        guard let start else { return nil }
        self.start = nil
        secondsToFirstPicture = (time - start).seconds
        return secondsToFirstPicture
    }

    func connectionFailed() { start = nil }
    func reconnected() { reconnections += 1 }
    func frameShown() { frames += 1 }

    func keyPressed(at time: Double) {
        if let pressedKey, time - pressedKey < Self.longestKeyWait { return }
        pressedKey = time
    }

    /// The times are in seconds of uptime.
    func pictureShown(arrival: Double, appearance: Double) {
        if let pressedKey, arrival > pressedKey {
            self.pressedKey = nil
            keyDelays = (keyDelays + [appearance - pressedKey]).suffix(Self.keyCount)
        }
        let delay = appearance - arrival
        delays.sum += delay
        delays.count += 1
        Profiling.signposter.emitEvent("Presented", "\(delay * 1000, format: .fixed(precision: 2)) ms")
    }

    func received(_ statistics: VideoStatistics) {
        video = statistics
        pictureRepairs += statistics.keyFrameRequests
    }

    func update(at time: ContinuousClock.Instant) {
        if delays.count > 0 { pictureDelay = delays.sum / Double(delays.count) }
        delays = (0, 0)
        if let sample {
            let seconds = (time - sample.time).seconds
            if seconds > 0 { framesPerSecond = Double(frames - sample.frames) / seconds }
        }
        sample = (frames, time)
    }
}

extension Duration {
    var seconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
