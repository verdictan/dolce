import SwiftUI

struct ConnectingView: View {
    let session: RemoteSession
    let cancel: () -> Void

    var body: some View {
        ContentUnavailableView {
            VStack {
                ProgressView().controlSize(.large).padding()
                Text("Connecting to \(session.mac.name)")
            }
        } description: {
            if session.usesHighPerformance { Text("The Mac screen goes blank until you disconnect.") }
        } actions: {
            Button("Cancel", role: .cancel, action: cancel).buttonStyle(.glass).controlSize(.large)
        }
    }
}
