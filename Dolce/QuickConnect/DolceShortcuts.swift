import AppIntents

struct DolceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ConnectToMac(),
            phrases: [
                "Connect to \(\.$mac) with \(.applicationName)",
                "Open \(\.$mac) in \(.applicationName)",
                "Connect to my Mac with \(.applicationName)",
            ],
            shortTitle: "Connect to Mac", systemImageName: "desktopcomputer"
        )
    }
}
