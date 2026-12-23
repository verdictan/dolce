import SwiftUI

struct SavedMacRow: View {
    let mac: SavedMac
    let open: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State private var isConfirmingDelete = false

    var body: some View {
        HStack {
            Button(action: open) {
                Label {
                    VStack(alignment: .leading) {
                        Text(mac.name).font(.headline)
                        Text(mac.address.summary).font(.subheadline).foregroundStyle(.secondary)
                        Label { Text(mac.mode.title) } icon: { Image(systemName: mac.mode.symbolName) }
                            .labelIconToTitleSpacing(4)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "macbook").foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Connects to this Mac")

            Button("Edit \(mac.name)", systemImage: "info.circle", action: edit)
                .labelStyle(.iconOnly)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .buttonStyle(.plain)
        }
        .swipeActions {
            Button("Delete", systemImage: "trash") { isConfirmingDelete = true }.tint(.red)
        }
        .contextMenu {
            Button("Connect", systemImage: "play", action: open)
            Button("Edit", systemImage: "pencil", action: edit)
            Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
        }
        .confirmationDialog("Delete \(mac.name)?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: delete)
        } message: {
            Text("Dolce removes the address and the password from this device. The Mac does not change.")
        }
    }
}
