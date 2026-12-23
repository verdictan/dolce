import SwiftUI

struct MacScreen: View {
    let picture: UIImage?
    let cornerRadius: CGFloat
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Color(white: 0.115)
                .overlay {
                    if let picture { Image(uiImage: picture).resizable().scaledToFill() }
                }
                .aspectRatio(1.6, contentMode: .fit)
                .clipShape(.rect(cornerRadius: cornerRadius))
                .contentShape(.rect(cornerRadius: cornerRadius))
                .contentShape(.contextMenuPreview, .rect(cornerRadius: cornerRadius))
                .shadow(color: .black.opacity(0.22), radius: 30, y: 24)
        }
        .buttonStyle(.plain)
    }
}
