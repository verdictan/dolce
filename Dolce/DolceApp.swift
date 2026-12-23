import SwiftUI

@main
struct DolceApp: App {
    @State private var store = MacStore()

    init() { GraphicsAccess.followApp() }

    var body: some Scene {
        WindowGroup { MacsView(store: store) }
    }
}
