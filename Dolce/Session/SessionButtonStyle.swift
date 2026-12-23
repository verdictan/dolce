import SwiftUI

struct SessionButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isOn ? .black : .white)
            .frame(minWidth: 44, minHeight: 44)
            .background {
                if isOn { Circle().fill(.white).padding(4) }
            }
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.5 : 1)
            .hoverEffect(.highlight)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityShowsLargeContentViewer()
    }
}
