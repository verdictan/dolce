import Foundation

/// The Mac sends each pasteboard item as a list of flavors. Dolce uses the types of `Clipboard`.
enum PasteboardArchive {
    static let maximumSize = 100 << 20

    static func encode(_ clipboard: Clipboard) -> Data {
        let (reserved, tagCount): (UInt32, UInt32) = (0, 0)
        var data = Data()
        for item in clipboard.items {
            data.append(bigEndian: UInt32(item.count))
            for type in [Clipboard.fileType] + Clipboard.types {
                guard let content = item[type] else { continue }
                data.append(counted: Data(type.utf8))
                data.append(bigEndian: reserved)
                data.append(bigEndian: tagCount)
                data.append(counted: content)
            }
        }
        return data
    }

    /// Gives the complete items if the archive is damaged.
    static func decode(_ archive: [UInt8]) -> Clipboard {
        var offset = 0
        func number() -> Int? {
            guard offset + 4 <= archive.count else { return nil }
            defer { offset += 4 }
            return Int(archive.bigEndian(at: offset, as: UInt32.self))
        }
        func counted() -> ArraySlice<UInt8>? {
            guard let count = number(), offset + count <= archive.count else { return nil }
            defer { offset += count }
            return archive[offset..<(offset + count)]
        }
        var items: [[String: Data]] = []
        while let flavorCount = number() {
            var item: [String: Data] = [:]
            for _ in 0..<flavorCount {
                guard let name = counted(), number() != nil, let tagCount = number() else { return Clipboard(items: items) }
                for _ in 0..<tagCount {
                    guard counted() != nil, counted() != nil else { return Clipboard(items: items) }
                }
                guard let content = counted() else { return Clipboard(items: items) }
                let type = String(decoding: name, as: UTF8.self)
                if Clipboard.types.contains(type) { item[type] = Data(content) }
            }
            items.append(item)
        }
        return Clipboard(items: items)
    }
}

private extension Data {
    mutating func append(counted content: Data) {
        append(bigEndian: UInt32(content.count))
        append(content)
    }
}
