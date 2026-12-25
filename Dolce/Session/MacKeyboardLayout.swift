import CoreGraphics

enum MacKey: Hashable {
    case character(Character)
    case special(UInt32, symbolName: String)
    case modifier(ModifierKey)
    case shift, symbols, space, dictate, leftButton, rightButton, hide

    var repeats: Bool {
        guard case .special(let keysym, _) = self else { return false }
        return [Keysym.backspace, Keysym.left, Keysym.right, Keysym.up, Keysym.down].contains(keysym)
    }

    /// VoiceOver reads this name.
    func name(showsSymbols: Bool) -> String {
        switch self {
        case .character(let character): String(character)
        case .special(Keysym.escape, _): String(localized: "Escape")
        case .special(Keysym.tab, _): String(localized: "Tab")
        case .special(Keysym.left, _): String(localized: "Left")
        case .special(Keysym.down, _): String(localized: "Down")
        case .special(Keysym.up, _): String(localized: "Up")
        case .special(Keysym.right, _): String(localized: "Right")
        case .special(Keysym.backspace, _): String(localized: "Delete")
        case .special: String(localized: "Return")
        case .modifier(let modifier): String(localized: modifier.title)
        case .shift: String(localized: "Shift")
        case .symbols: showsSymbols ? String(localized: "Letters") : String(localized: "Numbers and Symbols")
        case .space: String(localized: "Space")
        case .dictate: String(localized: "Dictate")
        case .leftButton: String(localized: "Click")
        case .rightButton: String(localized: "Right-Click")
        case .hide: String(localized: "Hide Keyboard")
        }
    }

    var isButton: Bool { self == .leftButton || self == .rightButton }
}

/// The keys of the Dolce keyboard. On an iPhone in landscape, it has two halves.
struct MacKeyboardLayout {
    struct Place {
        let key: MacKey
        let frame: CGRect
    }

    private typealias Row = [(key: MacKey?, weight: CGFloat)]

    private static let gap: CGFloat = 6
    private static let shifted: [Character: Character] = [
        "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(", "0": ")",
        "-": "_", "=": "+", "[": "{", "]": "}", "\\": "|", ";": ":", "'": "\"", ",": "<", ".": ">", "/": "?", "`": "~",
    ]

    let places: [Place]

    init(
        size: CGSize, halves: SessionLayout.KeyboardHalves? = nil, letters: LetterLayout = .qwerty, showsSymbols: Bool, isShifted: Bool
    ) {
        let letters = letters.rows
        func characters(_ text: String) -> Row {
            text.map { character in
                let shown = isShifted ? Self.shifted[character] ?? Character(character.uppercased()) : character
                return (.character(shown), 1)
            }
        }
        func special(_ keysym: UInt32, _ symbolName: String, _ weight: CGFloat = 1) -> Row {
            [(.special(keysym, symbolName: symbolName), weight)]
        }
        let commands = special(Keysym.escape, "escape") + special(Keysym.tab, "arrow.right.to.line")
            + [(.modifier(.control), 1), (.modifier(.option), 1), (.modifier(.command), 1)]
        let arrows = special(Keysym.left, "arrow.left") + special(Keysym.down, "arrow.down")
            + special(Keysym.up, "arrow.up") + special(Keysym.right, "arrow.right") + [(.hide, 1)]

        if let halves {
            let leftRows = [
                commands,
                characters(showsSymbols ? "12345" : letters[0].left),
                characters(showsSymbols ? "-=[]\\" : letters[1].left),
                [(.shift, 1)] + characters(showsSymbols ? "`/?@" : letters[2].left),
                [(.leftButton, 1.5), (.symbols, 1.2), (.space, 2.3)],
            ]
            let rightRows = [
                arrows,
                characters(showsSymbols ? "67890" : letters[0].right),
                characters(showsSymbols ? ";',." : letters[1].right) + special(Keysym.returnKey, "return"),
                characters(showsSymbols ? "!#$" : letters[2].right) + special(Keysym.backspace, "delete.left", 2),
                [(.space, 2.5), (.dictate, 1), (.rightButton, 1.5)],
            ]
            places = Self.places(leftRows, in: halves.left) + Self.places(rightRows, in: halves.right)
        } else {
            let middle = characters(letters[1].all)
            let inset: Row = middle.count < letters[0].all.count ? [(nil, 0.5)] : []
            places = Self.places([
                commands + arrows,
                characters(showsSymbols ? "1234567890" : letters[0].all),
                showsSymbols ? characters("-=[]\\;',./") : inset + middle + inset,
                [(.shift, 1.5)] + characters(showsSymbols ? "`!?@#$&" : letters[2].all) + special(Keysym.backspace, "delete.left", 1.5),
                [(.leftButton, 1.6), (.symbols, 1.3), (.dictate, 1), (.space, 3.2)] + special(Keysym.returnKey, "return", 1.3) + [(.rightButton, 1.6)],
            ], in: CGRect(origin: .zero, size: size))
        }
    }

    private static func rowHeight(in area: CGRect, count: Int) -> CGFloat {
        (area.height - gap * CGFloat(count + 1)) / CGFloat(count)
    }

    private static func places(_ rows: [Row], in area: CGRect) -> [Place] {
        let height = rowHeight(in: area, count: rows.count)
        var places: [Place] = []
        for (index, row) in rows.enumerated() {
            let unit = (area.width - gap * CGFloat(row.count + 1)) / row.reduce(0) { $0 + $1.weight }
            var x = area.minX + gap
            let y = area.minY + gap + CGFloat(index) * (height + gap)
            for (key, weight) in row {
                if let key { places.append(Place(key: key, frame: CGRect(x: x, y: y, width: unit * weight, height: height))) }
                x += unit * weight + gap
            }
        }
        return places
    }

    func place(at point: CGPoint) -> Place? {
        places.first { $0.frame.insetBy(dx: -Self.gap / 2, dy: -Self.gap / 2).contains(point) }
    }

    func key(at point: CGPoint) -> MacKey? { place(at: point)?.key }
}
