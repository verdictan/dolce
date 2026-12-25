import Foundation
import Observation

struct MacShortcut: Codable, Identifiable, Hashable {
    struct Key: Identifiable, Hashable {
        let name: String
        let keysym: UInt32
        var id: UInt32 { keysym }
    }

    static let keys: [Key] = {
        let characters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-=[]\\;',./`".map {
            Key(name: String($0), keysym: $0.lowercased().unicodeScalars.first!.value)
        }
        let special = [
            (String(localized: "Space"), Keysym.space), (String(localized: "Return"), Keysym.returnKey), (String(localized: "Tab"), Keysym.tab),
            (String(localized: "Escape"), Keysym.escape), (String(localized: "Delete"), Keysym.backspace),
            ("←", Keysym.left), ("→", Keysym.right), ("↑", Keysym.up), ("↓", Keysym.down),
            (String(localized: "Home"), Keysym.home), (String(localized: "End"), Keysym.end),
            (String(localized: "Page Up"), Keysym.pageUp), (String(localized: "Page Down"), Keysym.pageDown),
        ].map(Key.init)
        return characters + special + (0..<12).map { Key(name: "F\($0 + 1)", keysym: Keysym.f1 + $0) }
    }()

    var id = UUID()
    var name = ""
    private var app: String?
    var keysym = keys[0].keysym
    var modifiers: Set<ModifierKey> = [.command]

    init(name: String = "", keysym: UInt32 = keys[0].keysym, modifiers: Set<ModifierKey> = [.command]) {
        self.name = name
        self.keysym = keysym
        self.modifiers = modifiers
    }

    /// Without an app, the name is empty.
    var appName: String {
        get { app ?? "" }
        set { app = newValue.isEmpty ? nil : newValue }
    }

    /// Apple writes the modifiers in this order.
    var keyText: String {
        let symbols: [(ModifierKey, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let key = Self.keys.first { $0.keysym == keysym }?.name ?? ""
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }

    var title: String { name.isEmpty ? keyText : name }
}

@MainActor
@Observable
final class MacShortcutList {
    private static let key = "macShortcuts"
    @ObservationIgnored private let defaults: UserDefaults
    var shortcuts: [MacShortcut] {
        didSet { defaults.set(try? JSONEncoder().encode(shortcuts), forKey: Self.key) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        shortcuts = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([MacShortcut].self, from: $0) } ?? []
    }
}
