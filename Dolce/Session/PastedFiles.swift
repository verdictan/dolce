import UIKit
import UniformTypeIdentifiers

/// Copies of the files on the clipboard of this device.
@MainActor
enum PastedFiles {
    static func load(_ providers: [NSItemProvider], into folder: URL) async throws -> [URL] {
        var files: [URL] = []
        for (index, provider) in providers.enumerated() {
            let target = folder.appending(path: String(index), directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            files.append(try await provider.copyFile(into: target))
        }
        return files
    }
}

extension NSItemProvider {
    /// Text and pictures from an app are not files, unless the app marks them as attachments.
    var isFile: Bool {
        guard fileType != nil else { return false }
        return preferredPresentationStyle == .attachment || !registeredTypeIdentifiers.contains { identifier in
            guard let type = UTType(identifier) else { return false }
            return type.conforms(to: .text) || type.conforms(to: .image) || type.conforms(to: .url)
        }
    }

    private var fileType: UTType? {
        registeredTypeIdentifiers.lazy.compactMap { UTType($0) }.first { $0.conforms(to: .data) || $0.conforms(to: .directory) }
    }

    @MainActor
    fileprivate func copyFile(into folder: URL) async throws -> URL {
        guard let fileType else { throw CocoaError(.fileReadUnknown) }
        let suggestedName = suggestedName
        return try await withCheckedThrowingContinuation { continuation in
            _ = loadFileRepresentation(forTypeIdentifier: fileType.identifier) { file, error in
                continuation.resume(with: Result {
                    guard let file else { throw error ?? CocoaError(.fileReadUnknown) }
                    let target = folder.appending(path: Self.name(suggestedName, for: file))
                    try FileManager.default.copyItem(at: file, to: target)
                    return target
                })
            }
        }
    }

    private static func name(_ suggestedName: String?, for file: URL) -> String {
        guard let suggestedName, !suggestedName.isEmpty else { return file.lastPathComponent }
        let name = suggestedName.replacing("/", with: ":")
        let hasExtension = file.pathExtension.isEmpty || !URL(filePath: name).pathExtension.isEmpty
        return hasExtension ? name : "\(name).\(file.pathExtension)"
    }
}

extension UIPasteboard {
    /// This check does not ask the person for permission.
    var files: [NSItemProvider] { itemProviders.filter(\.isFile) }
}
