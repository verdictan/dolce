import Foundation

/// The Mac sends each pasteboard item as a list of flavors. Dolce uses the plain text.
enum PasteboardArchive {
    static let maximumSize = 100 << 20
    private static let textFlavor = "public.utf8-plain-text"

    static func encode(_ text: String) -> Data {
        let flavorCount: UInt32 = 1
        let (reserved, tagCount): (UInt32, UInt32) = (0, 0)
        var data = Data()
        data.append(bigEndian: flavorCount)
        data.append(counted: textFlavor)
        data.append(bigEndian: reserved)
        data.append(bigEndian: tagCount)
        data.append(counted: text)
        return data
    }

    static func text(in archive: [UInt8]) -> String? {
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
        while let flavorCount = number() {
            for _ in 0..<flavorCount {
                guard let name = counted(), number() != nil, let tagCount = number() else { return nil }
                for _ in 0..<tagCount {
                    guard counted() != nil, counted() != nil else { return nil }
                }
                guard let content = counted() else { return nil }
                if String(decoding: name, as: UTF8.self) == textFlavor { return String(decoding: content, as: UTF8.self) }
            }
        }
        return nil
    }
}

private extension Data {
    mutating func append(counted text: String) {
        append(bigEndian: UInt32(text.utf8.count))
        append(contentsOf: text.utf8)
    }
}
