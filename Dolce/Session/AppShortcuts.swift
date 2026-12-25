import Foundation

/// The shortcuts of one Mac app. Dolce cannot see which app is in front on the Mac.
struct AppShortcuts: Identifiable {
    let app: String
    let shortcuts: [MacShortcut]
    var id: String { app }

    /// The shortcuts of the person come after the usual ones.
    static func all(with own: [MacShortcut]) -> [AppShortcuts] {
        let apps = Set(own.map(\.appName)).subtracting([""] + usual.map(\.app)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return usual.map { set in AppShortcuts(app: set.app, shortcuts: set.shortcuts + own.filter { $0.appName == set.app }) }
            + apps.map { app in AppShortcuts(app: app, shortcuts: own.filter { $0.appName == app }) }
    }

    private static func shortcut(_ name: LocalizedStringResource, _ key: Character, _ modifiers: Set<ModifierKey> = [.command]) -> MacShortcut {
        MacShortcut(name: String(localized: name), keysym: key.unicodeScalars.first!.value, modifiers: modifiers)
    }

    static let usual = [
        AppShortcuts(app: "Finder", shortcuts: [
            shortcut("New Window", "n"), shortcut("New Folder", "n", [.shift, .command]), shortcut("Get Info", "i"),
            shortcut("Go to Folder", "g", [.shift, .command]), shortcut("Show Hidden Files", ".", [.shift, .command]),
        ]),
        AppShortcuts(app: "Safari", shortcuts: [
            shortcut("New Tab", "t"), shortcut("Close Tab", "w"), shortcut("Open Last Closed Tab", "t", [.shift, .command]),
            shortcut("Go to the Address", "l"), shortcut("Reload Page", "r"),
        ]),
        AppShortcuts(app: "Xcode", shortcuts: [
            shortcut("Run", "r"), shortcut("Stop", "."), shortcut("Build", "b"), shortcut("Test", "u"),
            shortcut("Open Quickly", "o", [.shift, .command]),
        ]),
        AppShortcuts(app: "Final Cut Pro", shortcuts: [
            shortcut("Play or Pause", " ", []), shortcut("Cut at the Playhead", "b"), shortcut("Add Marker", "m", []),
            shortcut("Import Media", "i"), shortcut("Show All in the Timeline", "z", [.shift]),
        ]),
        AppShortcuts(app: "Keynote", shortcuts: [
            shortcut("Play Slideshow", "p", [.option, .command]), shortcut("New Slide", "n", [.shift, .command]),
            shortcut("Duplicate", "d"), shortcut("Group", "g", [.option, .command]),
        ]),
        AppShortcuts(app: "Terminal", shortcuts: [
            shortcut("New Tab", "t"), shortcut("Stop the Command", "c", [.control]), shortcut("Clear the Screen", "k"),
        ]),
    ]
}
