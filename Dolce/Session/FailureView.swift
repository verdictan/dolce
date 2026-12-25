import SwiftUI

struct FailureView: View {
    let message: String
    /// Only if the Mac has a new SSH key.
    var trust: (() -> Void)?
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
                if let trust {
                    Button(action: trust) { Text("Trust the New Key").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                }
                Button(action: edit) { Text("Edit Mac").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
                Button(action: close) { Text("Close").foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.borderless)
            }
            .controlSize(.large)
            .fixedSize(horizontal: true, vertical: false)
        }
        .background(.regularMaterial)
    }
}
