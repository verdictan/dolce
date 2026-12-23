import SwiftUI

struct SessionKey: View {
    let title: LocalizedStringResource
    let symbolName: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(systemName: symbolName) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(SessionButtonStyle(isOn: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
