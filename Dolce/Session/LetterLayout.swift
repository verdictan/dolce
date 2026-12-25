import Foundation

/// The places of the letters on the Dolce keyboard.
enum LetterLayout: String, CaseIterable, Identifiable {
    case automatic, qwerty, azerty, qwertz, spanish

    struct Row {
        let left: String
        let right: String
        var all: String { left + right }
    }

    private static let key = "letterLayout"

    var id: Self { self }

    var name: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .qwerty: "QWERTY"
        case .azerty: "AZERTY"
        case .qwertz: "QWERTZ"
        case .spanish: "QWERTY (Ñ)"
        }
    }

    static func saved(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init) ?? .automatic
    }

    func save(in defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }

    /// Canada and Switzerland do not use the keyboard of France.
    static func usual(for language: Locale.Language) -> Self {
        switch (language.languageCode?.identifier, language.region?.identifier) {
        case ("fr", "CA"): .qwerty
        case ("fr", "CH"), ("it", "CH"), ("de", _): .qwertz
        case ("fr", _), ("nl", "BE"): .azerty
        case ("es", _): .spanish
        default: .qwerty
        }
    }

    var rows: [Row] {
        switch self {
        case .automatic: Self.usual(for: Locale.Language(identifier: Locale.preferredLanguages.first ?? "en")).rows
        case .qwerty: [Row(left: "qwert", right: "yuiop"), Row(left: "asdfg", right: "hjkl"), Row(left: "zxcv", right: "bnm")]
        case .azerty: [Row(left: "azert", right: "yuiop"), Row(left: "qsdfg", right: "hjklm"), Row(left: "wxcv", right: "bn'")]
        case .qwertz: [Row(left: "qwert", right: "zuiopü"), Row(left: "asdfg", right: "hjklöä"), Row(left: "yxcv", right: "bnm")]
        case .spanish: [Row(left: "qwert", right: "yuiop"), Row(left: "asdfg", right: "hjklñ"), Row(left: "zxcv", right: "bnm")]
        }
    }
}
