import SwiftUI

struct KeyRow: View {
    /// The width of a letter key on the smallest iPhone keyboard.
    private static let compactKeyWidth: CGFloat = 33
    private static let fadeWidth: CGFloat = 24
    let session: RemoteSession

    var body: some View {
        HStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                keys(width: 44, spacing: 4)
                keys(width: Self.compactKeyWidth, spacing: 0)
                ScrollView(.horizontal) { keys(width: 44, spacing: 4).padding(.trailing, Self.fadeWidth) }
                    .scrollIndicators(.hidden)
                    .fixedSize(horizontal: false, vertical: true)
                    .mask { fade }
            }
            .frame(maxWidth: .infinity)
            SessionKey(title: "Hide Keyboard", symbolName: "keyboard.chevron.compact.down") {
                session.isKeyboardVisible = false
            }
        }
        .padding(.horizontal, 8)
        .sensoryFeedback(.selection, trigger: session.stickyModifiers) { old, new in new.count > old.count }
    }

    private var fade: some View {
        HStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.fadeWidth)
        }
    }

    private func keys(width: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(ModifierKey.allCases) { modifier in
                SessionKey(
                    title: modifier.title, symbolName: modifier.symbolName,
                    isOn: session.stickyModifiers.contains(modifier), minimumWidth: width
                ) { session.toggleSticky(modifier) }
            }
            key("Escape", "escape", Keysym.escape, width)
            key("Tab", "arrow.right.to.line", Keysym.tab, width)
            key("Left", "arrow.left", Keysym.left, width, repeats: true)
            key("Down", "arrow.down", Keysym.down, width, repeats: true)
            key("Up", "arrow.up", Keysym.up, width, repeats: true)
            key("Right", "arrow.right", Keysym.right, width, repeats: true)
        }
    }

    private func key(
        _ title: LocalizedStringResource, _ symbolName: String, _ keysym: UInt32, _ width: CGFloat, repeats: Bool = false
    ) -> some View {
        SessionKey(title: title, symbolName: symbolName, minimumWidth: width, repeats: repeats) { session.press(keysym) }
    }
}
