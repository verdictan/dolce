import SwiftUI

@main
struct DolceApp: App {
    @State private var store = MacStore()

    var body: some Scene {
        WindowGroup { ConnectionListView(store: store) }
    }
}
