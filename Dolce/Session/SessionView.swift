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
            PictureInPictureSource(picture: session.pictureInPicture)
                .accessibilityHidden(true)
                .alert("Cannot Open Picture in Picture", item: Bindable(session.pictureInPicture).failure) { _ in
                    Button("OK") {}
                } message: {
                    Text($0)
                }
            RemoteDisplay(session: session)
                .ignoresSafeArea(.container)
                .accessibilityHidden(true)
            if session.phase.showsDesktop {
                SessionControls(session: session, close: close)
                FileExchangeNotice(files: session.files, timing: session.timing, paste: session.pasteSharedContent)
                DictationNotice(dictation: session.dictation)
                if session.isStandardFallback { StandardModeNotice(timing: session.timing) }
            }
            switch session.phase {
            case .connecting:
                ConnectingView(session: session, cancel: close).transition(.opacity)
            case .connected:
                EmptyView()
            case .reconnecting:
                ReconnectingView(session: session, cancel: close).transition(.opacity)
            case .failed(let message):
                FailureView(
                    message: message, retry: session.connect, edit: edit, close: close
                )
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: session.phase)
        .sensoryFeedback(trigger: session.phase) { previous, phase in
            switch phase {
            case .connecting, .reconnecting: nil
            case .connected: previous == .reconnecting ? nil : .success
            case .failed: .error
            }
        }
        .interactiveDismissDisabled()
        .alert("Cannot Copy Files", item: Bindable(session.files).failure) { _ in
            Button("OK") {}
        } message: {
            Text($0)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .onChange(of: session.phase.isFailed, initial: true) { _, isFailed in
            if isFailed { ScreenWake.end(session.id) } else { ScreenWake.begin(session.id) }
        }
        .onAppear { OpenSessions.shared.begin(session) }
        .onDisappear {
            OpenSessions.shared.end(session)
            ScreenWake.end(session.id)
            session.pictureInPicture.stop()
            session.disconnect()
        }
        .onChange(of: scenePhase) { previous, phase in
            switch phase {
            case .background: session.suspend()
            case .active: session.resume()
            case .inactive where previous == .background: session.resume()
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
        session.finish()
        dismiss()
    }
}
