import SwiftUI

struct UnreadableMacsView: View {
    let delete: () -> Void
    @State private var isConfirmingDelete = false

    var body: some View {
        ContentUnavailableView {
            Label("Cannot Read Your Macs", systemImage: "exclamationmark.triangle")
        } description: {
            Text("The list of saved Macs is damaged. To add Macs again, delete the list.")
        } actions: {
            Button("Delete List", role: .destructive) { isConfirmingDelete = true }
                .buttonStyle(.glassProminent)
                .confirmationDialog(
                    "Delete the list of saved Macs?", isPresented: $isConfirmingDelete, titleVisibility: .visible
                ) {
                    Button("Delete List", role: .destructive, action: delete)
                } message: {
                    Text("Dolce removes all saved addresses, passwords and pictures from this device. You cannot undo this.")
                }
        }
    }
}
