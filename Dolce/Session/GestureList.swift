import SwiftUI

struct GestureList: View {
    var body: some View {
        row("Move the pointer", "Drag one finger on the black area.", "cursorarrow.motionlines")
        row("Click", "Tap. On the picture, the click is at your finger.", "cursorarrow.click")
        row("Right-click", "Tap with two fingers. On the picture, you can also hold.", "contextualmenu.and.cursorarrow")
        row("Drag an object", "Drag on the picture. On the black area, hold first.", "hand.draw")
        row("Scroll", "Drag two fingers.", "arrow.up.and.down")
        row("Zoom", "Pinch. To move the zoomed picture, drag three fingers.", "plus.magnifyingglass")
        row("Show the controls", "Tap the gray handle, or swipe it.", "line.3.horizontal")
    }

    private func row(_ title: LocalizedStringKey, _ gesture: LocalizedStringKey, _ symbolName: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(gesture).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbolName).foregroundStyle(.tint)
        }
        .accessibilityElement(children: .combine)
    }
}
