import SwiftUI

struct ConnectingView: View {
    let mac: SavedMac
    let cancel: () -> Void

    var body: some View {
        ContentUnavailableView {
            VStack {
                ProgressView().controlSize(.large).padding()
                Text("Connecting to \(mac.name)")
            }
        } description: {
            if mac.usesHighPerformance { Text("The Mac screen goes blank until you disconnect.") }
        } actions: {
            Button("Cancel", role: .cancel, action: cancel).buttonStyle(.glass).controlSize(.large)
        }
    }
}
