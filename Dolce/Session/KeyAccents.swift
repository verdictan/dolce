import CoreGraphics

/// The characters that a long press on a key offers. The first one is the character of the key.
struct KeyAccents {
    private static let variants: [Character: String] = [
        "a": "áàâäãåæ", "c": "çćč", "e": "éèêëē", "i": "íìîï", "l": "ł", "n": "ñń", "o": "óòôöõøœ",
        "s": "ßśš", "u": "úùûüū", "y": "ýÿ", "z": "žźż", "$": "€£¥", "?": "¿", "!": "¡", "-": "–—", "'": "’‘", "\"": "“”„«»",
    ]
    private static let cellWidth: CGFloat = 40
    private static let gap: CGFloat = 6

    let options: [Character]
    let frames: [CGRect]

    static func variants(of character: Character) -> [Character] {
        let lowercase = Character(character.lowercased())
        guard let variants = variants[lowercase] else { return [] }
        guard character != lowercase else { return Array(variants) }
        // The capital of ß has two characters.
        return variants.map { $0.uppercased() }.filter { $0.count == 1 }.map(Character.init)
    }

    /// The options go to the side of the key that has more space.
    init?(of character: Character, at key: CGRect, in area: CGRect) {
        let variants = Self.variants(of: character)
        guard !variants.isEmpty else { return nil }
        options = [character] + variants
        let (left, right) = (key.midX - area.minX - Self.gap, area.maxX - Self.gap - key.midX)
        let width = min(Self.cellWidth, key.width + 2 * Self.gap, max(left, right) / (CGFloat(options.count) - 0.5))
        let goesRight = right >= width * (CGFloat(options.count) - 0.5) || right >= left
        let y = max(area.minY, key.minY - Self.gap - key.height)
        frames = options.indices.map { index in
            let distance = CGFloat(index) * width * (goesRight ? 1 : -1)
            return CGRect(x: key.midX - width / 2 + distance, y: y, width: width, height: key.height)
        }
    }

    func index(at x: CGFloat) -> Int {
        frames.indices.min { abs(frames[$0].midX - x) < abs(frames[$1].midX - x) } ?? 0
    }

    var frame: CGRect { frames.reduce(.null) { $0.union($1) } }
}
