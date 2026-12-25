import AVFoundation
import Speech

struct SpokenText: Sendable, Equatable {
    let text: String
    /// A text that is not final can still change.
    let isFinal: Bool
}

protocol SpeechListener: Sendable {
    /// Returns when the speech ends.
    func listen(onReady: @escaping @Sendable () async -> Void, onText: @escaping @Sendable (SpokenText) async -> Void) async throws
    /// The last words still arrive.
    func finish() async
}

enum DictationError: LocalizedError {
    case noMicrophone, unknownLanguage, noSpeechFiles

    var errorDescription: String? {
        switch self {
        case .noMicrophone: String(localized: "Dolce cannot use the microphone. Go to Settings > Apps > Dolce, and turn on Microphone.")
        case .unknownLanguage: String(localized: "Dictation is not available in the language of this device.")
        case .noSpeechFiles: String(localized: "This device does not have the files for dictation. Connect to the internet and try again.")
        }
    }
}

/// The device recognizes the speech itself. Nothing goes to a server.
actor MicrophoneListener: SpeechListener {
    private static let framesPerBuffer: AVAudioFrameCount = 4096
    private let engine = AVAudioEngine()
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzer: SpeechAnalyzer?
    private var isFinished = false

    func listen(onReady: @escaping @Sendable () async -> Void, onText: @escaping @Sendable (SpokenText) async -> Void) async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw DictationError.noMicrophone }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else { throw DictationError.unknownLanguage }
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []
        )
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw DictationError.noSpeechFiles
        }
        guard !isFinished, !Task.isCancelled else { return }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        let (sound, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.input = input
        try SoundSession.begin(records: true)
        defer {
            stopEngine()
            SoundSession.end(records: true)
        }
        do {
            try Self.record(from: engine, as: format, into: input)
            try await analyzer.start(inputSequence: sound)
            await onReady()
            for try await result in transcriber.results {
                await onText(SpokenText(text: String(result.text.characters), isFinal: result.isFinal))
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
        if Task.isCancelled { await analyzer.cancelAndFinishNow() }
    }

    func finish() async {
        isFinished = true
        stopEngine()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
    }

    private func stopEngine() {
        if engine.isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        input?.finish()
        input = nil
    }

    /// The tap runs on a thread of the sound system. Thus, it must not belong to the actor.
    private nonisolated static func record(
        from engine: AVAudioEngine, as format: AVAudioFormat, into input: AsyncStream<AnalyzerInput>.Continuation
    ) throws {
        let source = engine.inputNode.outputFormat(forBus: 0)
        guard source.sampleRate > 0, let converter = AVAudioConverter(from: source, to: format) else { throw DictationError.noMicrophone }
        engine.inputNode.installTap(onBus: 0, bufferSize: framesPerBuffer, format: source) { sound, _ in
            if let converted = convert(sound, with: converter) { input.yield(AnalyzerInput(buffer: converted)) }
        }
        engine.prepare()
        try engine.start()
    }

    private nonisolated static func convert(_ sound: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount((Double(sound.frameLength) * ratio).rounded(.up)) + 1
        guard let result = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var isTaken = false
        nonisolated(unsafe) let sound = sound
        let status = converter.convert(to: result, error: nil) { _, inputStatus in
            inputStatus.pointee = isTaken ? .noDataNow : .haveData
            defer { isTaken = true }
            return isTaken ? nil : sound
        }
        return status == .error || result.frameLength == 0 ? nil : result
    }
}
