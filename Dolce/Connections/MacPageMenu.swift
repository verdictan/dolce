import SwiftUI

struct MacPageMenu: View {
    let open: () -> Void
    var openInNewWindow: (() -> Void)?
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        Button("Connect", systemImage: "play", action: open)
        if let openInNewWindow {
            Button("Connect in New Window", systemImage: "macwindow.badge.plus", action: openInNewWindow)
        }
        Button("Edit", systemImage: "pencil", action: edit)
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
}
