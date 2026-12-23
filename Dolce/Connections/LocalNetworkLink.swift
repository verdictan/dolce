import SwiftUI

struct LocalNetworkLink: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open Local Network Settings", systemImage: "network") {
            if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
        }
    }
}
