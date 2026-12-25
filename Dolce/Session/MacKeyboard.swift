import SwiftUI

struct MacKeyboard: UIViewRepresentable {
    let session: RemoteSession
    let halves: SessionLayout.KeyboardHalves?
    let letters: LetterLayout
    /// A change of the sticky keys draws the keyboard again.
    let stickyModifiers: Set<ModifierKey>

    func makeUIView(context: Context) -> MacKeyboardView { MacKeyboardView(session: session) }

    func updateUIView(_ view: MacKeyboardView, context: Context) {
        view.halves = halves
        view.keysChanged()
    }
}
