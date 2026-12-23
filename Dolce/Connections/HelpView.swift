import SwiftUI

struct HelpView: View {
    private static let privacyPolicy = URL(string: "https://github.com/verdictan/dolce/blob/main/PRIVACY.md")!
    private static let support = URL(string: "https://github.com/verdictan/dolce/issues")!
    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Touch Gestures") { GestureList() }
                Section {
                    Link("Get Support", destination: Self.support)
                    Link("Privacy Policy", destination: Self.privacyPolicy)
                    NavigationLink("Acknowledgements") { AcknowledgementsView() }
                } footer: {
                    Text("Dolce \(Self.version)")
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
        }
    }
}
