import SwiftUI

struct SetupField<Field: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            field.accessibilityLabel(Text(title)).font(.title2).frame(minHeight: 40)
            Divider()
        }
    }
}
