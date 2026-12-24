import SwiftUI

/// Covers the last picture. A fast connection shows no message.
struct ReconnectingView: View {
    private static let messageDelay: Duration = .milliseconds(700)
    let session: RemoteSession
    let cancel: () -> Void
    @State private var showsMessage = false

    var body: some View {
        ZStack {
            Color.black.opacity(showsMessage ? 0.4 : 0.001).ignoresSafeArea().accessibilityHidden(true)
            if showsMessage {
                VStack(spacing: 16) {
                    VStack(spacing: 6) {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Reconnecting to \(session.mac.name)").font(.headline)
                        }
                        if session.lifecycle.wait == .network {
                            Text("Waiting for the network.").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Button("Cancel", role: .cancel, action: cancel).foregroundStyle(.white).frame(minWidth: 88, minHeight: 44)
                }
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 8)
                .glassEffect(.regular.tint(.black.opacity(0.6)), in: .rect(cornerRadius: 28))
                .padding()
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: showsMessage)
        .task {
            await session.timing.sleep(Self.messageDelay)
            showsMessage = true
        }
    }
}
