import SwiftUI

struct RemoteDisplay: UIViewRepresentable {
    let session: RemoteSession

    func makeUIView(context: Context) -> RemoteDisplayView { RemoteDisplayView(session: session) }
    func updateUIView(_ view: RemoteDisplayView, context: Context) {}
}
