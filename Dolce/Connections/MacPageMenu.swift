import SwiftUI

struct MacPageMenu: View {
    let open: () -> Void
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        Button("Connect", systemImage: "play", action: open)
        Button("Edit", systemImage: "pencil", action: edit)
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
}
