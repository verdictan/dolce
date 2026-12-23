import SwiftUI

struct OptionsMenu: View {
    @Bindable var session: RemoteSession
    @Binding var corner: ControlsCorner
    let showGestures: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Menu {
            Picker("Pointer", selection: $session.pointerMode) {
                ForEach(PointerMode.allCases) { mode in
                    Label { Text(mode.title) } icon: { Image(systemName: mode.symbolName) }
                }
            }
            .pickerStyle(.inline)
            Button("Gestures", systemImage: "questionmark.circle", action: showGestures)
            Divider()
            Button("Fit to Screen", systemImage: "arrow.down.right.and.arrow.up.left") {
                session.display?.resetZoom()
            }
            if !session.mac.usesHighPerformance {
                Toggle("Wide Color (P3)", systemImage: "paintpalette", isOn: $session.usesWideColor)
            }
            Button("Move Controls", systemImage: "arrow.up.left.and.arrow.down.right") {
                withAnimation(reduceMotion ? nil : .snappy) { corner = corner.next }
            }
        } label: {
            GlassKeyLabel(title: "Options", symbolName: "slider.horizontal.3")
        }
        .buttonStyle(.plain)
    }
}
