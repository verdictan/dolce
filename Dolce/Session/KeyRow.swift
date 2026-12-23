import SwiftUI

struct KeyRow: View {
    let session: RemoteSession

    var body: some View {
        HStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                keys
                ScrollView(.horizontal) { keys }
                    .scrollIndicators(.hidden)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            SessionKey(title: "Hide Keyboard", symbolName: "keyboard.chevron.compact.down") {
                session.isKeyboardVisible = false
            }
        }
        .padding(.horizontal, 8)
    }

    private var keys: some View {
        HStack(spacing: 4) {
            ForEach(ModifierKey.allCases) { modifier in
                SessionKey(
                    title: modifier.title, symbolName: modifier.symbolName,
                    isOn: session.stickyModifiers.contains(modifier)
                ) { session.toggleSticky(modifier) }
            }
            SessionKey(title: "Escape", symbolName: "escape") { session.press(Keysym.escape) }
            SessionKey(title: "Tab", symbolName: "arrow.right.to.line") { session.press(Keysym.tab) }
            SessionKey(title: "Left", symbolName: "arrow.left") { session.press(Keysym.left) }
            SessionKey(title: "Down", symbolName: "arrow.down") { session.press(Keysym.down) }
            SessionKey(title: "Up", symbolName: "arrow.up") { session.press(Keysym.up) }
            SessionKey(title: "Right", symbolName: "arrow.right") { session.press(Keysym.right) }
        }
    }
}
