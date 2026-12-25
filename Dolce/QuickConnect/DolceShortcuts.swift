import AppIntents

struct DolceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ConnectToMac(),
            phrases: [
                "Connect to \(\.$computer) with \(.applicationName)",
                "Open \(\.$computer) in \(.applicationName)",
                "Connect to my computer with \(.applicationName)",
            ],
            shortTitle: "Connect to Mac", systemImageName: "desktopcomputer"
        )
    }
}
