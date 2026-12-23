import SwiftUI

struct FailureView: View {
    let message: String
    let retry: () -> Void
    let edit: () -> Void
    let close: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Not Connected", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            VStack {
                Button(action: retry) { Text("Connect Again").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                Button(action: edit) { Text("Edit Mac").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
                Button(action: close) { Text("Close").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
            }
            .controlSize(.large)
            .fixedSize(horizontal: true, vertical: false)
        }
        .background(.black.opacity(0.7))
    }
}
