import UIKit
import UniformTypeIdentifiers

/// The files from the Mac. They stay on this device until the next copy, because other apps read them when they paste.
enum ReceivedFiles {
    static let directory = URL.temporaryDirectory.appending(path: "From Mac", directoryHint: .isDirectory)

    /// Each file has its own folder in the directory.
    static func delete(except files: [URL]) {
        let kept = Set(files.map { $0.deletingLastPathComponent().lastPathComponent })
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where !kept.contains(folder.lastPathComponent) {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @MainActor
    static func write(_ files: [URL], to pasteboard: UIPasteboard) {
        pasteboard.setItemProviders(files.map(provider), localOnly: true, expirationDate: nil)
    }

    private static func provider(for file: URL) -> NSItemProvider {
        let provider = NSItemProvider()
        let type = (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? .data
        provider.suggestedName = file.lastPathComponent
        provider.preferredPresentationStyle = .attachment
        provider.registerFileRepresentation(
            forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all
        ) { completion in
            completion(file, false, nil)
            return nil
        }
        return provider
    }
}
