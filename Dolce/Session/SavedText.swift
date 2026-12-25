import Foundation
import Observation

struct SavedText: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var text = ""

    var title: String { name.isEmpty ? String(text.prefix { !$0.isNewline }) : name }
}

@MainActor
@Observable
final class SavedTextList {
    private static let key = "savedTexts"
    @ObservationIgnored private let defaults: UserDefaults
    var texts: [SavedText] {
        didSet { defaults.set(try? JSONEncoder().encode(texts), forKey: Self.key) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        texts = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([SavedText].self, from: $0) } ?? []
    }
}
