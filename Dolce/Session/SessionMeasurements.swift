import Network
import Observation

/// The numbers that show how well a session works.
@MainActor
@Observable
final class SessionMeasurements {
    private(set) var secondsToFirstPicture: Double?
    private(set) var framesPerSecond = 0.0
    private(set) var video: VideoStatistics?
    private(set) var pictureRepairs = 0
    private(set) var reconnections = 0
    private(set) var interface: NWInterface.InterfaceType?

    @ObservationIgnored private var start: ContinuousClock.Instant?
    @ObservationIgnored private var frames = 0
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

    func received(_ statistics: VideoStatistics) {
        video = statistics
        pictureRepairs += statistics.keyFrameRequests
    }

    func updateFrameRate(at time: ContinuousClock.Instant) {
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
