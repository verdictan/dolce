import Foundation
import Observation

/// Speech becomes text on the Mac.
@MainActor
@Observable
final class Dictation {
    enum Phase { case off, preparing, listening, finishing }

    private(set) var phase = Phase.off
    /// The words that can still change. The Mac gets them when they are final.
    private(set) var heard = ""
    var failure: String?
    var isOn: Bool { phase != .off }

    @ObservationIgnored private let makeListener: () -> any SpeechListener
    @ObservationIgnored private var listener: (any SpeechListener)?
    @ObservationIgnored private var task: Task<Void, Never>?

    init(makeListener: @escaping () -> any SpeechListener) { self.makeListener = makeListener }

    func start(onText: @escaping @MainActor (String) -> Void) {
        guard !isOn else { return }
        failure = nil
        phase = .preparing
        let listener = makeListener()
        self.listener = listener
        task = Task { [weak self] in
            do {
                try await listener.listen { [weak self] in
                    await self?.listens()
                } onText: { [weak self] spoken in
                    await self?.heard(spoken, onText)
                }
            } catch {
                if !Task.isCancelled { self?.failure = error.localizedDescription }
            }
            if !Task.isCancelled { self?.reset() }
        }
    }

    func stop() {
        guard phase == .listening || phase == .preparing, let listener else { return }
        phase = .finishing
        Task { await listener.finish() }
    }

    func cancel() {
        guard isOn else { return }
        task?.cancel()
        if let listener { Task { await listener.finish() } }
        reset()
    }

    private func listens() { if phase == .preparing { phase = .listening } }

    private func heard(_ spoken: SpokenText, _ onText: @MainActor (String) -> Void) {
        guard isOn, !Task.isCancelled else { return }
        heard = spoken.isFinal ? "" : spoken.text
        if spoken.isFinal { onText(spoken.text) }
    }

    private func reset() {
        phase = .off
        heard = ""
        listener = nil
        task = nil
    }
}
