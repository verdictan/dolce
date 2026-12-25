import SwiftUI

struct GestureList: View {
    var body: some View {
        row("Move the pointer", "Drag one finger on the black area.", "cursorarrow.motionlines")
        row("Click", "Tap. On the picture, the click is at your finger.", "cursorarrow.click")
        row("Right-click", "Tap with two fingers. On the picture, you can also hold.", "contextualmenu.and.cursorarrow")
        row("Drag an object", "Drag on the picture. On the black area, hold first.", "hand.draw")
        row("Scroll", "Drag two fingers. Or drag one finger on the right edge of the black area.", "arrow.up.and.down")
        row("Zoom", "Pinch. To move the zoomed picture, drag three fingers.", "plus.magnifyingglass")
        row("Show the controls", "Tap the gray handle, or swipe it.", "line.3.horizontal")
        if UIDevice.current.userInterfaceIdiom == .pad {
            row("Draw with Apple Pencil", "Draw on the picture. To see where you will draw, hold the tip above the screen, if your iPad supports hover.", "applepencil.tip")
            row("Right-click with Apple Pencil", "Squeeze Apple Pencil Pro. To use a double tap, turn it on in Shortcuts.", "contextualmenu.and.cursorarrow")
        }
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
