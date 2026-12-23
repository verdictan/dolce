import SwiftUI

struct SessionView: View {
    let session: RemoteSession
    let editMac: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RemoteDisplay(session: session)
                .ignoresSafeArea(.container)
            switch session.phase {
            case .connecting:
                ConnectingView(mac: session.mac, cancel: close)
            case .connected:
                SessionControls(session: session, close: close)
            case .failed(let message):
                FailureView(message: message, retry: session.connect, edit: edit, close: close)
            }
        }
        .preferredColorScheme(.dark)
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

    private func edit() {
        editMac()
        close()
    }

    private func close() {
        session.disconnect()
        dismiss()
    }
}
