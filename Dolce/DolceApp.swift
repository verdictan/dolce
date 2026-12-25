import GameController
import SwiftUI

@main
struct DolceApp: App {
    @State private var store = MacStore()

    init() {
        GraphicsAccess.followApp()
        // iOS starts to look for hardware keyboards only after the first read.
        _ = GCKeyboard.coalesced
    }

    var body: some Scene {
        WindowGroup { MacsView(store: store) }
    }
}
