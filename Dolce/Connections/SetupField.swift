import SwiftUI

/// One row of a form: the title and its text field.
struct SetupField<Field: View>: View {
    let title: LocalizedStringResource
    let focus: () -> Void
    @ViewBuilder let field: Field
    @ScaledMetric private var titleWidth: CGFloat = 104
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(title)
                .frame(width: typeSize.isAccessibilitySize ? nil : titleWidth, alignment: .leading)
                .accessibilityHidden(true)
            field.accessibilityLabel(Text(title))
        }
        .frame(minHeight: 32)
        .contentShape(.rect)
        .onTapGesture(perform: focus)
    }
}
