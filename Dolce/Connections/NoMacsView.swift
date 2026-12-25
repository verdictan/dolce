import SwiftUI

struct NoMacsView: View {
    let isBlocked: Bool
    var hasFoundMacs = false
    let add: () -> Void
    let openDemo: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No Macs")
            } icon: {
                Image(systemName: "macbook.slash").symbolRenderingMode(.hierarchical).foregroundStyle(.tint)
            }
        } description: {
            if isBlocked {
                Text("Dolce needs access to your local network to find Macs.")
            } else if hasFoundMacs {
                Text("Dolce found a Mac on your network. Add it to connect.")
            } else {
                Text("On the Mac, open System Settings > General > Sharing. Then turn on Screen Sharing.")
            }
        } actions: {
            if isBlocked {
                LocalNetworkLink().buttonStyle(.glassProminent)
            } else {
                Button("Add Mac", action: add).buttonStyle(.glassProminent).controlSize(.large)
                Button("Try the Demo Mac", action: openDemo).buttonStyle(.glass).controlSize(.large)
                if !hasFoundMacs { MacSearchProgress().font(.subheadline).padding(.top) }
            }
        }
    }
}

struct MacSearchProgress: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("Looking for Macs on your network")
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}
