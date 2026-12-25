import Foundation
import UniformTypeIdentifiers

extension NSItemProvider {
    var fileType: UTType? {
        registeredTypeIdentifiers.lazy.compactMap { UTType($0) }.first {
            !$0.conforms(to: .url) && ($0.conforms(to: .data) || $0.conforms(to: .directory))
        }
    }

    @MainActor
    func copyFile(into folder: URL) async throws -> URL {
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
