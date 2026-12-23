import Foundation
@testable import Dolce

/// Time that moves only when the test moves it.
final class ManualTiming: @unchecked Sendable {
    private struct Sleeper {
        var id: UUID
        var wake: CheckedContinuation<Void, Never>
    }

    private let lock = NSLock()
    private var instant = ContinuousClock.now
    private var sleepers: [Sleeper] = []
    private var requested: [Duration] = []

    var sleeps: [Duration] { lock.withLock { requested } }
    var sleeperCount: Int { lock.withLock { sleepers.count } }

    var timing: Timing {
        Timing(now: { self.lock.withLock { self.instant } }, sleep: { await self.sleep($0) })
    }

    func advance(_ duration: Duration) { lock.withLock { instant += duration } }

    func wake() {
        let woken = lock.withLock {
            defer { sleepers = [] }
            return sleepers
        }
        woken.forEach { $0.wake.resume() }
    }

    private func sleep(_ duration: Duration) async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let isCancelled = lock.withLock {
                    requested.append(duration)
                    if !Task.isCancelled { sleepers.append(Sleeper(id: id, wake: continuation)) }
                    return Task.isCancelled
                }
                if isCancelled { continuation.resume() }
            }
        } onCancel: {
            lock.withLock {
                let index = sleepers.firstIndex { $0.id == id }
                return index.map { sleepers.remove(at: $0) }
            }?.wake.resume()
        }
    }
}

final class ManualUptime: @unchecked Sendable {
    private let lock = NSLock()
    private var time = 100.0

    func now() -> Double { lock.withLock { time } }
    func advance(_ seconds: Double) { lock.withLock { time += seconds } }
}
