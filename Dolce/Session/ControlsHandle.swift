import SwiftUI

struct ControlsHandle: View {
    let session: RemoteSession
    let isVertical: Bool

    private var hitSize: CGSize {
        if isVertical { return CGSize(width: 44, height: session.showsControls ? 44 : 88) }
        return CGSize(width: 88, height: session.showsControls ? 24 : 44)
    }

    var body: some View {
        Button { session.showsControls.toggle() } label: {
            Capsule()
                .fill(.gray)
                .frame(width: isVertical ? 5 : 40, height: isVertical ? 40 : 5)
                .frame(width: hitSize.width, height: hitSize.height)
                .contentShape(.rect)
                .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(session.showsControls ? "Hide Controls" : "Show Controls")
    }
}
