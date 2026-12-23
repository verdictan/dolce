import SwiftUI

struct GlassKeyLabel: View {
    let title: LocalizedStringResource
    let symbolName: String
    var isOn = false

    var body: some View {
        Label { Text(title) } icon: { Image(systemName: symbolName) }
            .labelStyle(.iconOnly)
            .font(.body)
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: 44, height: 44)
            .background {
                if isOn { Circle().fill(.tint).padding(4) }
            }
            .contentShape(.rect)
            .hoverEffect(.highlight)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityShowsLargeContentViewer()
    }
}
