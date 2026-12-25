import SwiftUI

struct ScrollStrip: View {
    let area: CGRect?

    var body: some View {
        ZStack {
            if let area { track(in: area).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.25), value: area)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func track(in area: CGRect) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "chevron.up")
            Capsule().fill(.white.opacity(0.14)).frame(width: 4)
            Image(systemName: "chevron.down")
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.gray)
        .padding(.vertical, 16)
        .frame(width: area.width, height: area.height)
        .position(x: area.midX, y: area.midY)
        .ignoresSafeArea(.container)
    }
}
