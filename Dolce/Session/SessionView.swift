import SwiftUI

struct SessionView: View {
    let session: RemoteSession
    let editMac: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
                .accessibilityElement()
                .accessibilityLabel("Mac screen")
                .accessibilityDirectTouch(options: .requiresActivation)
                .accessibilitySortPriority(1)
            RemoteDisplay(session: session)
                .ignoresSafeArea(.container)
                .accessibilityHidden(true)
            switch session.phase {
            case .connecting:
                ConnectingView(session: session, cancel: close).transition(.opacity)
            case .connected:
                TrackpadHint(session: session)
                SessionControls(session: session, close: close)
                if session.isStandardFallback { StandardModeNotice(timing: session.timing) }
            case .failed(let message):
                FailureView(message: message, retry: session.connect, edit: edit, close: close).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: session.phase)
        .sensoryFeedback(trigger: session.phase) { _, phase in
            switch phase {
            case .connecting: nil
            case .connected: .success
            case .failed: .error
            }
        }
        .interactiveDismissDisabled()
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .onAppear(perform: ScreenWake.begin)
        .onDisappear {
            ScreenWake.end()
            session.disconnect()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: session.suspend()
            case .active: session.resume()
            default:
                session.display?.releaseHardwareKeys()
                session.savePicture()
            }
        }
    }

    private func edit() {
        editMac()
        close()
    }

    private func close() {
        session.savePicture()
        session.disconnect()
        dismiss()
    }
}
