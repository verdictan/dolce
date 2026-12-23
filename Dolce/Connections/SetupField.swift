import SwiftUI

struct SetupField<Field: View>: View {
    let title: LocalizedStringResource
    let isFocused: Bool
    let focus: () -> Void
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            field.accessibilityLabel(Text(title)).font(.title3).frame(minHeight: 40)
            Rectangle()
                .fill(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator))
                .frame(height: isFocused ? 2 : 1)
                .frame(height: 2, alignment: .top)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
        .contentShape(.rect)
        .onTapGesture(perform: focus)
    }
}
