import SwiftUI

struct MacPageView: View {
    let page: MacPage
    let pictures: MacPictures
    let open: () -> Void
    let edit: (SavedMac) -> Void
    let delete: (SavedMac) -> Void
    @State var isConfirmingDelete = false
    @ScaledMetric(wrappedValue: 34, relativeTo: .largeTitle) private var compactNameSize: Double
    @ScaledMetric(wrappedValue: 48, relativeTo: .largeTitle) private var regularNameSize: Double
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isLarge: Bool { sizeClass == .regular && verticalSizeClass == .regular }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            switch page {
            case .saved(let mac):
                MacScreen(picture: pictures[mac.id], cornerRadius: isLarge ? 20 : 12, transitionID: mac.id, open: open)
                    .accessibilityLabel("Connect to \(mac.name)")
                    .contextMenu {
                        MacPageMenu(
                            open: open, openInNewWindow: supportsMultipleWindows ? { openWindow(value: mac.id) } : nil,
                            edit: { edit(mac) }, delete: { isConfirmingDelete = true }
                        )
                    }
                    .task(id: mac.id) { await pictures.load(mac.id) }
                    .confirmationDialog("Delete \(mac.name)?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { delete(mac) }
                    } message: {
                        Text("Dolce removes the address, the password and the picture from this device. The Mac does not change.")
                    }
                name
                Label(
                    mac.usesHighPerformance ? "High Performance" : "Standard",
                    systemImage: mac.usesHighPerformance ? "bolt.fill" : "display"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, 6)
                Button("Edit") { edit(mac) }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Edit \(mac.name)")
            case .nearby:
                MacScreen(picture: nil, cornerRadius: isLarge ? 20 : 12, open: open)
                    .accessibilityLabel("Set up \(page.name)")
                name
                Button("Set Up", action: open)
                    .font(.headline)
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
