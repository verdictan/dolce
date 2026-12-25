import UIKit

/// Copies files between the Mac and this device, one after the other.
@MainActor
@Observable
final class FileExchange {
    enum Notice: Equatable {
        case fromMac(Double)
        case toMac(Double)
        case copied(Int)
        /// Content from a different app is on the clipboard of the Mac.
        case readyToPaste
    }

    private enum Failure: Error {
        case stopped
    }

    /// The Mac does not answer if it cannot read a file.
    private static let answerTimeout: Duration = .seconds(15)
    private static let copiedNoticeDuration: Duration = .seconds(2)

    private(set) var notice: Notice?
    var failure: String?
    var isActive: Bool { task != nil }

    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var lastTransfer: UInt32 = 0
    @ObservationIgnored private var updates: (transfer: UInt32, continuation: AsyncStream<FileTransferUpdate>.Continuation)?
    @ObservationIgnored private var lastUpdate: ContinuousClock.Instant

    init(timing: Timing) {
        self.timing = timing
        lastUpdate = timing.now()
    }

    func cancel() {
        task?.cancel()
        task = nil
        notice = nil
    }

    /// The connection ended.
    func interrupt() {
        guard isActive else { return }
        cancel()
        failure = String(localized: "The connection to the Mac stopped before the copy was complete.")
    }

    func handle(_ transfer: UInt32, _ update: FileTransferUpdate) {
        guard let updates, updates.transfer == transfer else { return }
        lastUpdate = timing.now()
        updates.continuation.yield(update)
    }

    /// Copies files of the Mac to the clipboard of this device.
    func fetch(_ paths: [String], through client: any RemoteClient, to pasteboard: UIPasteboard, onEnd: @escaping () -> Void) {
        run(.fromMac(0), failure: String(localized: "The Mac did not send the files. Make sure that your account on the Mac can open them.")) { [self] in
            var files: [URL] = []
            for path in paths {
                files.append(try await fetch(path, through: client) { fraction in
                    self.notice = .fromMac((Double(files.count) + fraction) / Double(paths.count))
                })
            }
            ReceivedFiles.write(files, to: pasteboard)
            ReceivedFiles.delete(except: files)
            onEnd()
            show(.copied(files.count))
        }
    }

    /// Copies files of this device to a new folder on the Mac, and gives their paths.
    func store(
        _ providers: [NSItemProvider], through client: any RemoteClient,
        onEnd: @escaping ([String]) -> Void, onFailure: @escaping () -> Void
    ) {
        let localFolder = URL.temporaryDirectory.appending(path: "To Mac \(UUID().uuidString)", directoryHint: .isDirectory)
        let copies = PastedFiles.copies(of: providers, into: localFolder)
        store(through: client, onEnd: onEnd, onFailure: onFailure) {
            try await PastedFiles.files(from: copies)
        } cleanUp: {
            try? FileManager.default.removeItem(at: localFolder)
        }
    }

    func store(
        through client: any RemoteClient, onEnd: @escaping ([String]) -> Void, onFailure: @escaping () -> Void = {},
        files: @escaping () async throws -> [URL], cleanUp: @escaping () -> Void = {}
    ) {
        run(.toMac(0), failure: String(localized: "Dolce could not read or send the files. If iOS asks, tap Allow Paste. To change this, go to Settings > Apps > Dolce > Paste from Other Apps.")) { [self] in
            let macFolder = "/private/tmp/Dolce-\(UUID().uuidString)"
            defer { cleanUp() }
            do {
                let files = try await files()
                var paths: [String] = []
                for (index, file) in files.enumerated() {
                    try Task.checkCancellation()
                    let folder = "\(macFolder)/\(index)"
                    let sender = FileSender(file: file, folder: folder, transfer: nextTransfer(), client: client)
                    do {
                        try await sender.send { [weak self] fraction in
                            await self?.showSent((Double(index) + fraction) / Double(files.count))
                        }
                    } catch {
                        client.send(FileCopy.stop(transfer: sender.transfer))
                        throw error
                    }
                    paths.append("\(folder)/\(file.lastPathComponent)")
                }
                try Task.checkCancellation()
                onEnd(paths)
            } catch {
                if !Task.isCancelled { onFailure() }
                throw error
            }
        }
    }

    func offerPaste() { notice = .readyToPaste }

    func dismissNotice() { notice = nil }

    private func showSent(_ fraction: Double) {
        if case .toMac = notice { notice = .toMac(fraction) }
    }

    private func run(_ first: Notice, failure message: String, _ work: @escaping () async throws -> Void) {
        cancel()
        failure = nil
        notice = first
        task = Task {
            do {
                try await work()
                guard !Task.isCancelled else { return }
                task = nil
                switch notice {
                case .copied, .readyToPaste: break
                default: notice = nil
                }
            } catch {
                guard !Task.isCancelled else { return }
                task = nil
                notice = nil
                failure = message
            }
        }
    }

    private func show(_ result: Notice) {
        notice = result
        Task { [weak self, timing] in
            await timing.sleep(Self.copiedNoticeDuration)
            if self?.notice == result { self?.notice = nil }
        }
    }

    private func nextTransfer() -> UInt32 {
        lastTransfer += 1
        return lastTransfer
    }

    private func fetch(
        _ path: String, through client: any RemoteClient, onProgress: (Double) -> Void
    ) async throws -> URL {
        let transfer = nextTransfer()
        let (stream, continuation) = AsyncStream.makeStream(of: FileTransferUpdate.self)
        updates = (transfer, continuation)
        lastUpdate = timing.now()
        let watchdog = Task { [weak self, timing] in
            while !Task.isCancelled, let self, timing.now() - lastUpdate < Self.answerTimeout {
                await timing.sleep(Self.answerTimeout)
            }
            continuation.finish()
        }
        defer { watchdog.cancel() }
        client.send(FileCopy.fetch(path, transfer: transfer))
        for await update in stream {
            switch update {
            case .progress(let fraction): onProgress(fraction)
            case .finished(let file): return file
            case .failed: throw Failure.stopped
            }
        }
        client.send(FileCopy.stop(transfer: transfer))
        throw Failure.stopped
    }
}
