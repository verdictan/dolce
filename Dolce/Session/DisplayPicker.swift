import SwiftUI

struct DisplayPicker: View {
    let session: RemoteSession

    var body: some View {
        List {
            switch session.displaySearch {
            case .none, .searching:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Asking the Mac for its displays")
                }
            case .found(let displays) where displays.count > 1:
                Section {
                    choice(Text("All Displays"), size: nil, id: nil)
                    ForEach(Array(displays.enumerated()), id: \.element.id) { index, display in
                        choice(
                            display.isMain ? Text("Main Display") : Text("Display \(index + 1)"),
                            size: "\(display.width) × \(display.height)", id: display.id
                        )
                    }
                }
            case .found:
                Text("This Mac has only one display.")
            case .unavailable:
                Text("The Mac did not send a list of its displays.")
            }
        }
        .onAppear(perform: session.findDisplays)
    }

    private func choice(_ title: Text, size: String?, id: MacDisplay.ID?) -> some View {
        Button { session.showDisplay(id) } label: {
            HStack {
                VStack(alignment: .leading) {
                    title
                    if let size { Text(verbatim: size).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                if session.shownDisplay == id { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(session.shownDisplay == id ? .isSelected : [])
    }
}
