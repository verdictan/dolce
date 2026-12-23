import SwiftUI

struct MacPageView: View {
    let page: MacPage
    let pictures: MacPictures
    let open: () -> Void
    let edit: (SavedMac) -> Void
    let delete: (SavedMac) -> Void
    @State private var isConfirmingDelete = false
    @ScaledMetric(relativeTo: .largeTitle) private var compactNameSize = 40
    @ScaledMetric(relativeTo: .largeTitle) private var regularNameSize = 56
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isLarge: Bool { sizeClass == .regular && verticalSizeClass == .regular }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            switch page {
            case .saved(let mac):
                MacScreen(picture: pictures[mac.id], cornerRadius: isLarge ? 20 : 12, open: open)
                    .accessibilityLabel("Connect to \(mac.name)")
                    .contextMenu {
                        Button("Connect", systemImage: "play", action: open)
                        Button("Edit", systemImage: "pencil") { edit(mac) }
                        Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
                    }
                    .task(id: mac.id) { await pictures.load(mac.id) }
                    .confirmationDialog("Delete \(mac.name)?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { delete(mac) }
                    } message: {
                        Text("Dolce removes the address, the password and the picture from this device. The Mac does not change.")
                    }
                name
                Button("Edit") { edit(mac) }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Edit \(mac.name)")
            case .nearby:
                MacScreen(picture: nil, cornerRadius: isLarge ? 20 : 12, open: open)
                    .accessibilityLabel("Set up \(page.name)")
                name
                Button("Set Up", action: open)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(QuietButtonStyle())
    }

    private var name: some View {
        let size = isLarge ? regularNameSize : compactNameSize
        let lines = typeSize.isAccessibilitySize ? 2 : 1
        return Text(page.name)
            .font(.system(size: size, weight: .semibold))
            .multilineTextAlignment(.center)
            .lineLimit(lines)
            .minimumScaleFactor(0.4)
            .frame(height: size * 1.2 * CGFloat(lines))
            .padding(.top, isLarge ? 48 : verticalSizeClass == .compact ? 12 : 40)
            .accessibilityAddTraits(.isHeader)
    }
}
