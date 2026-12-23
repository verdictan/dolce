import ImageIO
import Observation
import OSLog
import UIKit
import UniformTypeIdentifiers

/// The last picture of each Mac. The pictures stay on this device, and iOS encrypts them while the device is locked.
@MainActor
@Observable
final class MacPictures {
    static let maximumWidth = 1600
    private static let directory = URL.applicationSupportDirectory.appending(path: "Pictures", directoryHint: .isDirectory)
    private static let log = Logger(subsystem: "dolce", category: "pictures")

    private var images: [UUID: UIImage] = [:]

    subscript(id: UUID) -> UIImage? { images[id] }

    func load(_ id: UUID) async {
        guard images[id] == nil, let image = await Self.read(Self.file(id)), images[id] == nil else { return }
        images[id] = image
    }

    func save(_ picture: CGImage, for id: UUID) async {
        images[id] = UIImage(cgImage: picture)
        do {
            try await Self.write(picture, to: Self.file(id))
        } catch {
            Self.log.error("Cannot save a picture: \(error.localizedDescription)")
        }
    }

    func delete(for id: UUID) throws {
        try Self.remove(Self.file(id))
        images[id] = nil
    }

    func deleteAll() throws {
        try Self.remove(Self.directory)
        images = [:]
    }

    private static func file(_ id: UUID) -> URL { directory.appending(path: "\(id.uuidString).heic") }

    private static func remove(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }

    @concurrent
    private nonisolated static func read(_ url: URL) async -> UIImage? {
        await UIImage(contentsOfFile: url.path(percentEncoded: false))?.byPreparingForDisplay()
    }

    @concurrent
    private nonisolated static func write(_ picture: CGImage, to url: URL) async throws {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, picture, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }

        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try (data as Data).write(to: url, options: [.atomic, .completeFileProtection])
    }
}
