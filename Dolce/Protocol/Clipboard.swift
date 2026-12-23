import UIKit

/// The content that the Mac and this device can exchange. Each item has one or more formats.
struct Clipboard: Equatable, Sendable {
    static let textType = "public.utf8-plain-text"
    /// Only for the Mac. The Mac does not send files with its clipboard.
    static let fileType = "public.file-url"
    static let types = [textType, "public.rtf", "public.html", "public.png", "public.jpeg", "public.tiff"]

    var items: [[String: Data]]

    init(items: [[String: Data]]) { self.items = items.filter { !$0.isEmpty } }

    init(text: String) { self.init(items: [[Self.textType: Data(text.utf8)]]) }

    init(macFiles paths: [String]) {
        self.init(items: paths.map { path in
            let file = URL(filePath: path, directoryHint: .notDirectory)
            return [Self.fileType: Data(file.absoluteString.utf8), Self.textType: Data(file.lastPathComponent.utf8)]
        })
    }

    /// The paths from the command Copy as Pathname of the Finder.
    var paths: [String] {
        guard let text = items.first?[Self.textType] else { return [] }
        let lines = String(decoding: text, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        return lines.allSatisfy { $0.hasPrefix("/") } ? lines : []
    }

    /// The Mac sends the content back without the files, and can add formats.
    func isEcho(of sent: Clipboard) -> Bool {
        let texts = items.map { $0[Self.textType] }
        return self == sent || (texts.contains { $0 != nil } && texts == sent.items.map { $0[Self.textType] })
    }

    var isEmpty: Bool { items.allSatisfy { $0.values.allSatisfy(\.isEmpty) } }
    var size: Int { items.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } } }
}

@MainActor
extension Clipboard {
    /// The result is nil if the person does not let Dolce paste.
    init?(_ pasteboard: UIPasteboard) {
        var items = (0..<pasteboard.numberOfItems).map { index in
            Self.types.reduce(into: [String: Data]()) { formats, type in
                formats[type] = pasteboard.data(forPasteboardType: type, inItemSet: [index])?.first { !$0.isEmpty }
            }
        }
        if items.allSatisfy(\.isEmpty) {
            if let text = pasteboard.string ?? pasteboard.url?.absoluteString {
                items = [[Self.textType: Data(text.utf8)]]
            } else if let picture = pasteboard.image?.pngData() {
                items = [["public.png": picture]]
            }
        }
        self.init(items: items)
        if isEmpty { return nil }
    }

    /// Universal Clipboard must not send the content back to the Mac.
    func write(to pasteboard: UIPasteboard) {
        pasteboard.setItems(items, options: [.localOnly: true])
    }
}

extension UIPasteboard {
    /// This check does not ask the person for permission.
    var hasContentForMac: Bool { hasStrings || hasImages || hasURLs || !files.isEmpty }
}
