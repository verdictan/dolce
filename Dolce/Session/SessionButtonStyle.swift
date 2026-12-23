import SwiftUI

struct SessionButtonStyle: ButtonStyle {
    var isOn = false
    var minimumWidth: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isOn ? .black : configuration.role == .destructive ? .red : .white)
            .frame(minWidth: minimumWidth, minHeight: 44)
            .background {
                if isOn { RoundedRectangle(cornerRadius: 10).fill(.white).padding(.horizontal, 1).padding(.vertical, 4) }
            }
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.5 : 1)
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.2), value: configuration.isPressed)
            .hoverEffect(.highlight)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityShowsLargeContentViewer()
    }
}
