import SwiftUI

struct TrackpadHint: View {
    let session: RemoteSession

    var body: some View {
        ZStack {
            if let area = session.trackpadHintArea { hint(in: area).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.25), value: session.trackpadHintArea == nil)
    }

    private func hint(in area: CGRect) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "hand.point.up.left")
                .font(.largeTitle.weight(.light))
                .foregroundStyle(.gray)
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            Text("Move the pointer from here.").foregroundStyle(.white.opacity(0.8))
            Text("Tap to click. Scroll on the right edge.").font(.subheadline).foregroundStyle(.gray)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal)
        .frame(width: area.width, height: area.height)
        .position(x: area.midX, y: area.midY)
        .allowsHitTesting(false)
        .ignoresSafeArea(.container)
    }
}
