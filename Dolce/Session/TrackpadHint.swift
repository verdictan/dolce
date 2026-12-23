import SwiftUI

struct TrackpadHint: View {
    let session: RemoteSession

    var body: some View {
        if let area = session.trackpadHintArea {
            Text("Move the pointer from here.")
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .frame(width: area.width, height: area.height)
                .position(x: area.midX, y: area.midY)
                .allowsHitTesting(false)
                .ignoresSafeArea(.container)
        }
    }
}
