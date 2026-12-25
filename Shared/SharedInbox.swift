import Foundation

/// Text or files that a person shared from a different app and that wait for one Mac.
struct SharedContent: Codable, Equatable, Identifiable {
    var id = UUID()
    let mac: UUID
    var date = Date.now
    var text: String?
}

/// The share extension fills this folder, and the app empties it. Each content has its own folder.
struct SharedInbox: Sendable {
    private static let lifetime: TimeInterval = 24 * 60 * 60
    private static let contentName = "content.json"
    private static let requestName = "requested"
    let directory: URL

    static var shared: SharedInbox? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return SharedInbox(directory: container.appending(path: "Shared", directoryHint: .isDirectory))
    }

    private func folder(of id: UUID) -> URL { directory.appending(path: id.uuidString, directoryHint: .isDirectory) }

    private func filesFolder(of id: UUID) -> URL { folder(of: id).appending(path: "Files", directoryHint: .isDirectory) }

    /// Two files can have the same name. Thus, each file gets its own folder.
    func makeFolder(for id: UUID, index: Int) throws -> URL {
        let folder = filesFolder(of: id).appending(path: String(index), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The app sees a content only after this call. Thus, the files must be complete first.
    func add(_ content: SharedContent) throws {
        try FileManager.default.createDirectory(at: folder(of: content.id), withIntermediateDirectories: true)
        try JSONEncoder().encode(content).write(to: folder(of: content.id).appending(path: Self.contentName), options: .atomic)
    }

    /// The oldest content comes first. Old contents go away.
    func contents(at now: Date = .now) -> [SharedContent] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        var contents: [SharedContent] = []
        for folder in folders {
            let content = (try? Data(contentsOf: folder.appending(path: Self.contentName)))
                .flatMap { try? JSONDecoder().decode(SharedContent.self, from: $0) }
            let date = content?.date ?? (try? folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? now
            if now.timeIntervalSince(date) > Self.lifetime {
                try? FileManager.default.removeItem(at: folder)
            } else if let content {
                contents.append(content)
            }
        }
        return contents.sorted { $0.date < $1.date }
    }

    func files(of content: SharedContent) -> [URL] {
        let manager = FileManager.default
        let folders = (try? manager.contentsOfDirectory(at: filesFolder(of: content.id), includingPropertiesForKeys: nil)) ?? []
        return folders
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .flatMap { (try? manager.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
    }

    func delete(_ id: UUID) { try? FileManager.default.removeItem(at: folder(of: id)) }

    /// The Mac of the newest content that did not ask for a connection before.
    func takeRequest() -> UUID? {
        func mark(_ content: SharedContent) -> URL { folder(of: content.id).appending(path: Self.requestName) }
        let new = contents().filter { !FileManager.default.fileExists(atPath: mark($0).path) }
        for content in new { try? Data().write(to: mark(content)) }
        return new.last?.mac
    }
}
