import Foundation

/// Sends one file or folder to a folder of the Mac.
struct FileSender {
    let file: URL
    let folder: String
    let transfer: UInt32
    let client: any RemoteClient

    @concurrent
    func send(onProgress: @Sendable (Double) async -> Void) async throws {
        let contents = try Self.contents(of: file)
        let total = max(1, contents.reduce(0) { $0 + $1.item.size })
        var (sent, reportedPercent) = (0, 0)
        client.send(FileCopy.store(in: folder, transfer: transfer))
        client.send(FileCopy.summary(of: contents.map(\.item), transfer: transfer))
        for (url, item) in contents {
            client.send(FileCopy.item(item, transfer: transfer))
            guard item.kind == .file, item.size > 0 else { continue }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var missing = item.size
            while missing > 0 {
                try Task.checkCancellation()
                let bytes = try handle.read(upToCount: min(missing, FileCopy.maximumContentSize)) ?? Data()
                guard !bytes.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                await client.deliver(FileCopy.content(bytes, transfer: transfer))
                missing -= bytes.count
                sent += bytes.count
                let percent = sent * 100 / total
                guard percent > reportedPercent else { continue }
                reportedPercent = percent
                await onProgress(Double(sent) / Double(total))
            }
        }
        await client.deliver(FileCopy.end(transfer: transfer))
    }

    /// A folder comes immediately before its content.
    static func contents(of file: URL) throws -> [(url: URL, item: FileCopy.Item)] {
        guard let top = try item(file, level: 0) else { throw CocoaError(.fileReadUnknown) }
        var contents = [(file, top)]
        guard top.kind == .folder,
              let enumerator = FileManager.default.enumerator(at: file, includingPropertiesForKeys: Array(properties))
        else { return contents }
        while let url = enumerator.nextObject() as? URL {
            if let item = try item(url, level: enumerator.level) { contents.append((url, item)) }
        }
        return contents
    }

    private static let properties: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey,
    ]

    private static func item(_ url: URL, level: Int) throws -> FileCopy.Item? {
        let values = try url.resourceValues(forKeys: properties)
        let isFolder = values.isDirectory == true
        guard isFolder || values.isRegularFile == true else { return nil }
        let modified = values.contentModificationDate ?? .now
        return FileCopy.Item(
            kind: isFolder ? .folder : .file, name: url.lastPathComponent, level: level, size: isFolder ? 0 : values.fileSize ?? 0,
            created: values.creationDate ?? modified, modified: modified
        )
    }
}
