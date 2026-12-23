import SwiftUI

struct SessionKey: View {
    let title: LocalizedStringResource
    let symbolName: String
    var isOn = false
    var minimumWidth: CGFloat = 44
    var repeats = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(systemName: symbolName) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(SessionButtonStyle(isOn: isOn, minimumWidth: minimumWidth))
        .buttonRepeatBehavior(repeats ? .enabled : .disabled)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
