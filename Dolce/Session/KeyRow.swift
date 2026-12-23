import SwiftUI

struct KeyRow: View {
    let session: RemoteSession

    var body: some View {
        ViewThatFits(in: .horizontal) {
            keys
            ScrollView(.horizontal) { keys }
                .scrollIndicators(.hidden)
                .fixedSize(horizontal: false, vertical: true)
                .clipShape(.capsule)
        }
    }

    private var keys: some View {
        HStack(spacing: 4) {
            ForEach(ModifierKey.allCases) { modifier in
                GlassKey(
                    modifier.title, symbolName: modifier.symbolName, isOn: session.stickyModifiers.contains(modifier)
                ) { session.toggleSticky(modifier) }
            }
            Divider().frame(height: 24)
            GlassKey("Escape", symbolName: "escape") { session.press(Keysym.escape) }
            GlassKey("Tab", symbolName: "arrow.right.to.line") { session.press(Keysym.tab) }
            GlassKey("Left", symbolName: "arrow.left") { session.press(Keysym.left) }
            GlassKey("Down", symbolName: "arrow.down") { session.press(Keysym.down) }
            GlassKey("Up", symbolName: "arrow.up") { session.press(Keysym.up) }
            GlassKey("Right", symbolName: "arrow.right") { session.press(Keysym.right) }
        }
        .padding(.horizontal, 4)
    }
}
