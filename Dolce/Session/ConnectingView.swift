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
            switch session.lifecycle.wait {
            case .busyMac: Text("The Mac closes its previous session. This takes a few seconds.")
            case .network: Text("Waiting for the network.")
            case .sleepingMac: Text("The Mac does not answer. If it is in sleep, it can need some time to wake.")
            case .standardMode: Text("High Performance is not available. Dolce changes to Standard mode.")
            case .mac: if session.usesHighPerformance { Text("The Mac screen goes blank until you disconnect.") }
            }
        } actions: {
            Button("Cancel", role: .cancel, action: cancel).buttonStyle(.glass).controlSize(.large)
        }
        .background {
            if let picture = session.lastPicture {
                Color.black
                    .overlay { Image(uiImage: picture).resizable().scaledToFill().blur(radius: 40).opacity(0.35) }
                    .clipped()
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
        }
    }
}
