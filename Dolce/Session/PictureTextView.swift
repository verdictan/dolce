import SwiftUI
import VisionKit

/// Lets the person select text in the picture of the Mac, also in an image or a video.
struct PictureTextView: View {
    enum Search {
        case searching, empty
        case found(UIImage, ImageAnalysis)
    }

    static var isSupported: Bool { ImageAnalyzer.isSupported }

    let session: RemoteSession
    @State private var search = Search.searching

    var body: some View {
        Group {
            switch search {
            case .searching:
                ProgressView("Searching for text")
            case .empty:
                ContentUnavailableView(
                    "No Text", systemImage: "text.viewfinder", description: Text("Dolce found no text in the picture of the Mac.")
                )
            case .found(let picture, let analysis):
                SelectableText(picture: picture, analysis: analysis)
                    .ignoresSafeArea(edges: .bottom)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Copy All") { session.pasteboard.string = analysis.transcript }
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { search = await find() }
    }

    private func find() async -> Search {
        guard let image = await session.fullPicture() else { return .empty }
        let picture = UIImage(cgImage: image)
        let analysis = try? await ImageAnalyzer().analyze(picture, configuration: .init(.text))
        guard let analysis, analysis.hasResults(for: .text) else { return .empty }
        return .found(picture, analysis)
    }
}

private struct SelectableText: UIViewRepresentable {
    private static let maximumZoom: CGFloat = 6
    let picture: UIImage
    let analysis: ImageAnalysis

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let image = UIImageView()
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { image }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let (scroll, image) = (UIScrollView(), context.coordinator.image)
        image.image = picture
        image.contentMode = .scaleAspectFit
        image.isUserInteractionEnabled = true
        image.frame = scroll.bounds
        image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let interaction = ImageAnalysisInteraction()
        interaction.preferredInteractionTypes = .textSelection
        interaction.analysis = analysis
        image.addInteraction(interaction)
        scroll.addSubview(image)
        scroll.maximumZoomScale = Self.maximumZoom
        scroll.delegate = context.coordinator
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {}
}
