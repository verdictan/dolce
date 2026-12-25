import SwiftUI

struct GestureList: View {
    var body: some View {
        row("Move the pointer", "Slide one finger on the picture. The pointer follows your finger.", "cursorarrow.motionlines")
        row("Click", "Tap the picture. The click is at your finger.", "cursorarrow.click")
        row("Right-click", "Tap with two fingers, or hold one finger and lift it.", "contextualmenu.and.cursorarrow")
        row("Drag an object", "Hold one finger, then slide.", "hand.draw")
        row("Scroll", "Slide two fingers up, down or sideways. This scrolls the window below your fingers.", "arrow.up.and.down.and.arrow.left.and.right")
        row("Open the keyboard", "Tap the keyboard button. The keyboard also opens when you tap a text field, if no hardware keyboard is connected.", "keyboard")
        row("Use the keyboard as a trackpad", "Slide one finger over the keys to move the pointer, or two fingers to scroll. To drag, hold Click and slide a different finger.", "rectangle.and.hand.point.up.left")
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
