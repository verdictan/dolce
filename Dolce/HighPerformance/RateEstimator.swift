import Foundation

/// Estimates the rate that the network can carry. The Mac gets this value in each rate report.
struct RateEstimator {
    static let maximumKilobits = 60_000.0
    private static let minimumKilobits = 1_500.0
    private static let congestedLossPercent = 2.0
    private static let congestedDelay = 0.05
    private static let marginBelowReceivedRate = 0.85
    private static let largestReduction = 0.5
    private static let growthPerSecond = 1.15

    private(set) var kilobits = maximumKilobits

    mutating func update(with statistics: VideoStatistics) {
        let isCongested = statistics.lossPercent > Self.congestedLossPercent || statistics.addedDelay > Self.congestedDelay
        if isCongested {
            let carried = statistics.megabitsPerSecond * 1000 * Self.marginBelowReceivedRate
            kilobits = max(Self.minimumKilobits, min(kilobits, max(carried, kilobits * Self.largestReduction)))
        } else {
            kilobits = min(Self.maximumKilobits, kilobits * pow(Self.growthPerSecond, statistics.seconds))
        }
    }
}
