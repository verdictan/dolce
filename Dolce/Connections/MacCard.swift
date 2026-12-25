import SwiftUI

struct MacCard: View {
    let mac: SavedMac
    let pictures: MacPictures
    let open: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State var isConfirmingDelete = false
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openWindow) private var openWindow
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(spacing: 0) {
            MacScreen(picture: pictures[mac.id], cornerRadius: 12, transitionID: mac.id, open: open)
                .accessibilityLabel("Connect to \(mac.name)")
                .contextMenu {
                    MacMenu(
                        open: open, openInNewWindow: supportsMultipleWindows ? { openWindow(value: mac.id) } : nil,
                        edit: edit, delete: { isConfirmingDelete = true }
                    )
                }
                .task(id: mac.id) { await pictures.load(mac.id) }
                .confirmationDialog("Delete \(mac.name)?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive, action: delete)
                } message: {
                    Text("Dolce removes the address, the password and the picture from this device. The Mac does not change.")
                }
            HStack(spacing: 5) {
                Image(systemName: mac.usesHighPerformance ? "bolt.fill" : "display")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(mac.usesHighPerformance ? "High Performance" : "Standard")
                Text(mac.name)
                    .font(sizeClass == .regular ? .headline : .subheadline.weight(.semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.top, 8)
            Button("Edit", action: edit)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Edit \(mac.name)")
                .buttonStyle(QuietButtonStyle())
        }
    }
}
