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
                .contextMenu { menu }
                .task(id: mac.id) { await pictures.load(mac.id) }
                .confirmationDialog("Delete \(mac.name)?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive, action: delete)
                } message: {
                    Text("Dolce removes the address, the password and the picture from this device. The Mac does not change.")
                }
            Menu { menu } label: {
                VStack(spacing: 2) {
                    Text("\(mac.name) \(arrow)")
                        .font(sizeClass == .regular ? .headline : .subheadline.weight(.semibold))
                        .lineLimit(2)
                    if sizeClass == .regular {
                        Text(mac.address.summary).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .top)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Options for \(mac.name)")
            .padding(.top, 8)
        }
    }

    private var arrow: Text {
        Text(Image(systemName: "chevron.down")).font(.caption2.bold()).foregroundStyle(.secondary)
    }

    private var menu: some View {
        MacMenu(
            open: open, openInNewWindow: supportsMultipleWindows ? { openWindow(value: mac.id) } : nil,
            edit: edit, delete: { isConfirmingDelete = true }
        )
    }
}
