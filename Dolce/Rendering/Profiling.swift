import Darwin
import os

enum Profiling {
    /// Instruments shows these intervals in the Points of Interest track.
    static let signposter = OSSignposter(subsystem: "dolce", category: .pointsOfInterest)

    /// Seconds on the clock of `CAMetalDrawable.presentedTime`.
    static var uptime: Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }
}
