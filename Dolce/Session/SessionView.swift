import SwiftUI

struct SessionView: View {
    let session: RemoteSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            RemoteDisplay(session: session)
                .ignoresSafeArea(.container)
            switch session.phase {
            case .connecting:
                ConnectingView(name: session.mac.name, cancel: close)
            case .connected:
                SessionControls(session: session, close: close)
            case .failed(let message):
                FailureView(message: message, retry: session.connect, close: close)
            }
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            session.connect()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            session.disconnect()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: session.suspend()
            case .active: session.resume()
            default: session.display?.releaseHardwareKeys()
            }
        }
    }

    private func close() {
        session.disconnect()
        dismiss()
    }
}

private struct ConnectingView: View {
    let name: String
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            ProgressView().controlSize(.large)
            Text("Connecting to \(name)").font(.headline)
            Button("Cancel", role: .cancel, action: cancel).buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct FailureView: View {
    let message: String
    let retry: () -> Void
    let close: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Not Connected", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Reconnect", action: retry).buttonStyle(.glassProminent)
            Button("Close", action: close).buttonStyle(.glass)
        }
        .background(.black.opacity(0.7))
    }
}
