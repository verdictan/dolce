import Foundation
import UniformTypeIdentifiers

@MainActor
struct SharedItems {
    let providers: [NSItemProvider]

    func save(for mac: UUID, in inbox: SharedInbox) async throws {
        var content = SharedContent(mac: mac)
        var texts: [String] = []
        var files = 0
        do {
            for provider in providers {
                if let text = await text(of: provider) {
                    texts.append(text)
                } else {
                    _ = try await provider.copyFile(into: inbox.makeFolder(for: content.id, index: files))
                    files += 1
                }
            }
            if files == 0, texts.isEmpty { throw CocoaError(.fileReadUnknown) }
            if !texts.isEmpty { content.text = texts.joined(separator: "\n") }
            try inbox.add(content)
        } catch {
            inbox.delete(content.id)
            throw error
        }
    }

    /// The result is nil for a file. A text file also has a file address.
    private func text(of provider: NSItemProvider) async -> String? {
        guard !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { return nil }
        if provider.canLoadObject(ofClass: URL.self) { return await load(URL.self, from: provider)?.absoluteString }
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) { return await load(String.self, from: provider) }
        return nil
    }

    private func load<Value: _ObjectiveCBridgeable & Sendable>(_ type: Value.Type, from provider: NSItemProvider) async -> Value?
    where Value._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: type) { value, _ in continuation.resume(returning: value) }
        }
    }
}
