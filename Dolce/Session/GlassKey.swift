import SwiftUI

struct GlassKey: View {
    let title: LocalizedStringResource
    let symbolName: String
    var isOn = false
    let action: () -> Void

    init(
        _ title: LocalizedStringResource, symbolName: String, isOn: Bool = false, action: @escaping () -> Void
    ) {
        self.title = title
        self.symbolName = symbolName
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            GlassKeyLabel(title: title, symbolName: symbolName, isOn: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
