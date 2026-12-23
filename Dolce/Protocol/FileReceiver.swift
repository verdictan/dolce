import Foundation

enum FileTransferUpdate: Sendable {
    case progress(Double)
    case finished(URL)
    case failed
}

/// Writes the files that the Mac sends. Only the protocol thread uses it.
final class FileReceiver {
    private struct Damage: Error {}

    private struct Transfer {
        let id: UInt32
        let folder: URL
        let total: Int
        let inflater = Inflater()
        var top: URL?
        /// The open folders, from the outside to the inside.
        var parents: [URL]
        var file: FileHandle?
        var missingContent = 0
        var received = 0
        var reportedPercent = 0
    }

    private let directory: URL
    private var transfer: Transfer?

    init(directory: URL = ReceivedFiles.directory) { self.directory = directory }

    deinit { discard() }

    /// The message starts after its size field.
    func handle(_ message: UnsafeRawBufferPointer) -> (id: UInt32, update: FileTransferUpdate)? {
        guard message.count >= FileCopy.headerSize else { return nil }
        let id = message.bigEndian(at: 4, as: UInt32.self)
        let body = UnsafeRawBufferPointer(rebasing: message[FileCopy.headerSize...])
        do {
            let command = FileCopy.Command(rawValue: message.bigEndian(at: 2))
            if command == .summary {
                try begin(id, body)
                return nil
            }
            guard command == .end || transfer?.id == id else { return nil }
            switch command {
            case .item: try open(body)
            case .content: return try receive(content(of: body)).map { (id, $0) }
            case .compressedContent: return try receive(inflatedContent(of: body)).map { (id, $0) }
            case .end: return (id, .finished(try finish(id, body)))
            case .stop: throw Damage()
            default: break
            }
            return nil
        } catch {
            discard()
            return (id, .failed)
        }
    }

    private func begin(_ id: UInt32, _ body: UnsafeRawBufferPointer) throws {
        discard()
        guard body.count >= 16 else { throw Damage() }
        let folder = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let total = Int(clamping: body.bigEndian(at: 8, as: UInt64.self))
        transfer = Transfer(id: id, folder: folder, total: total, parents: [folder])
    }

    private func open(_ body: UnsafeRawBufferPointer) throws {
        let nameStart = 104
        guard body.count >= nameStart else { throw Damage() }
        let nameLength = Int(body.bigEndian(at: 100, as: UInt16.self))
        guard nameStart + nameLength <= body.count else { throw Damage() }
        let name = String(decoding: body[nameStart..<(nameStart + nameLength)], as: UTF8.self)
        let level = Int(body.bigEndian(at: 92, as: UInt16.self))
        guard var transfer, transfer.missingContent == 0, let kind = FileCopy.Kind(rawValue: body[0]),
              level < transfer.parents.count, (level == 0) == (transfer.top == nil),
              !name.isEmpty, name != ".", name != "..", !name.contains(where: { $0 == "/" || $0 == "\0" })
        else { throw Damage() }
        try transfer.file?.close()
        transfer.file = nil
        transfer.parents.removeSubrange((level + 1)...)
        let url = transfer.parents[level].appending(path: name, directoryHint: kind == .folder ? .isDirectory : .notDirectory)
        switch kind {
        case .folder:
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            transfer.parents.append(url)
        case .file:
            try Data().write(to: url, options: .withoutOverwriting)
            transfer.file = try FileHandle(forWritingTo: url)
            transfer.missingContent = Int(clamping: body.bigEndian(at: 42, as: UInt64.self))
        case .link:
            // A link points to a file on the Mac.
            break
        }
        if level == 0 {
            guard kind != .link else { throw Damage() }
            transfer.top = url
        }
        self.transfer = transfer
    }

    private func content(of body: UnsafeRawBufferPointer) throws -> UnsafeRawBufferPointer {
        guard body.count >= 4 else { throw Damage() }
        return try bytes(of: body, from: 4, count: body.bigEndian(at: 0, as: UInt32.self))
    }

    private func inflatedContent(of body: UnsafeRawBufferPointer) throws -> UnsafeRawBufferPointer {
        guard let transfer, body.count >= 10 else { throw Damage() }
        let size = Int(body.bigEndian(at: 2, as: UInt32.self))
        guard size <= FileCopy.maximumMessageSize else { throw Damage() }
        let input = try bytes(of: body, from: 10, count: body.bigEndian(at: 6, as: UInt32.self))
        let output = try transfer.inflater.inflate(input, limit: size)
        guard output.count == size else { throw Damage() }
        return output
    }

    private func bytes(of body: UnsafeRawBufferPointer, from start: Int, count: UInt32) throws -> UnsafeRawBufferPointer {
        guard start + Int(count) <= body.count else { throw Damage() }
        return UnsafeRawBufferPointer(rebasing: body[start..<(start + Int(count))])
    }

    /// The resource fork comes after the content of the file. iOS cannot use it.
    private func receive(_ bytes: UnsafeRawBufferPointer) throws -> FileTransferUpdate? {
        guard var transfer else { return nil }
        let content = bytes.prefix(transfer.missingContent)
        if !content.isEmpty { try transfer.file?.write(contentsOf: Data(content)) }
        transfer.missingContent -= content.count
        transfer.received += bytes.count
        let fraction = min(1, Double(transfer.received) / Double(max(1, transfer.total)))
        let percent = Int(fraction * 100)
        defer { self.transfer = transfer }
        guard percent > transfer.reportedPercent else { return nil }
        transfer.reportedPercent = percent
        return .progress(fraction)
    }

    private func finish(_ id: UInt32, _ body: UnsafeRawBufferPointer) throws -> URL {
        guard let transfer, transfer.id == id, let top = transfer.top, transfer.missingContent == 0,
              body.prefix(4).allSatisfy({ $0 == 0 })
        else { throw Damage() }
        try transfer.file?.close()
        self.transfer = nil
        return top
    }

    private func discard() {
        guard let transfer else { return }
        try? transfer.file?.close()
        try? FileManager.default.removeItem(at: transfer.folder)
        self.transfer = nil
    }
}
