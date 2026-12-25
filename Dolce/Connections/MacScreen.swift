import SwiftUI

extension EnvironmentValues {
    @Entry var sessionTransition: Namespace.ID?
}

struct MacScreen: View {
    static let ratio: CGFloat = 1.6

    let picture: UIImage?
    let cornerRadius: CGFloat
    var transitionID: UUID?
    let open: () -> Void
    @Environment(\.sessionTransition) private var sessionTransition

    var body: some View {
        Button(action: open) {
            if let transitionID, let sessionTransition {
                screen.matchedTransitionSource(id: transitionID, in: sessionTransition) {
                    $0.clipShape(.rect(cornerRadius: cornerRadius))
                }
            } else {
                screen
            }
        }
        .buttonStyle(PressableStyle())
        .hoverEffect(.lift)
    }

    private var screen: some View {
        Color(white: 0.115)
            .overlay(alignment: .top) {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill().transition(.opacity)
                } else {
                    Image(systemName: "macbook")
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.light)
                        .scaleEffect(0.25)
                        .foregroundStyle(.white.opacity(0.35))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: picture == nil)
            .aspectRatio(Self.ratio, contentMode: .fit)
            .clipShape(.rect(cornerRadius: cornerRadius))
            .overlay { RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.white.opacity(0.12)) }
            .contentShape(.rect(cornerRadius: cornerRadius))
            .contentShape(.contextMenuPreview, .rect(cornerRadius: cornerRadius))
            .contentShape(.hoverEffect, .rect(cornerRadius: cornerRadius))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
    }
}
