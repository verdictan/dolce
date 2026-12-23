import SwiftUI

struct AcknowledgementsView: View {
    private static let maximumWidth: CGFloat = 560
    private static let notice = try! String(
        contentsOf: Bundle.main.url(forResource: "Notice", withExtension: "txt")!, encoding: .utf8
    )

    var body: some View {
        ScrollView {
            Text(verbatim: Self.notice)
                .font(.subheadline)
                .textSelection(.enabled)
                .padding(.horizontal, 32)
                .padding(.vertical)
                .frame(maxWidth: Self.maximumWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }
}
