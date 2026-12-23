struct Timing: Sendable {
    static let system = Timing(now: { .now }, sleep: { try? await Task.sleep(for: $0) })

    var now: @Sendable () -> ContinuousClock.Instant
    /// Also returns early if the task is cancelled.
    var sleep: @Sendable (Duration) async -> Void
}
