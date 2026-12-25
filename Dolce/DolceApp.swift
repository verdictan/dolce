import GameController
import SwiftUI

@main
struct DolceApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var store = MacStore()

    init() {
        GraphicsAccess.followApp()
        // iOS starts to look for hardware keyboards only after the first read.
        _ = GCKeyboard.coalesced
    }

    var body: some Scene {
        WindowGroup(for: SavedMac.ID.self) { mac in MacsView(store: store, startMac: mac) }
    }
}
