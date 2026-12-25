import SwiftUI

struct ShareView: View {
    private enum Phase: Equatable {
        case choosing, saving, failed
        case saved(String)
    }

    let macs: [OfferedMac]
    let items: SharedItems
    let close: () -> Void
    @State private var phase = Phase.choosing

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .choosing where macs.isEmpty:
                    ContentUnavailableView("No Macs", systemImage: "desktopcomputer", description: Text("Open Dolce and add a Mac"))
                case .choosing:
                    List(macs, id: \.id) { mac in
                        Button { save(for: mac) } label: { Label { Text(verbatim: mac.name).foregroundStyle(Color.primary) } icon: { Image(systemName: "desktopcomputer") } }
                    }
                case .saving:
                    ProgressView("Preparing")
                case .saved(let name):
                    ContentUnavailableView(
                        "Open Dolce to Send", systemImage: "checkmark.circle",
                        description: Text("Dolce connects to \(name) and sends the content.")
                    )
                case .failed:
                    ContentUnavailableView(
                        "Cannot Share", systemImage: "exclamationmark.triangle", description: Text("Dolce could not read the content.")
                    )
                }
            }
            .navigationTitle("Share to Mac")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close, action: close) }
            }
        }
        .tint(Color("AccentColor"))
    }

    private func save(for mac: OfferedMac) {
        phase = .saving
        Task {
            do {
                guard let inbox = SharedInbox.shared else { throw CocoaError(.fileWriteUnknown) }
                try await items.save(for: mac.id, in: inbox)
                phase = .saved(mac.name)
            } catch {
                phase = .failed
            }
        }
    }
}
