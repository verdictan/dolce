import SwiftUI

struct ControlsHandle: View {
    private static let swipeDistance: CGFloat = 12
    let session: RemoteSession
    let isVertical: Bool
    @GestureState private var isPressed = false

    private var hitSize: CGSize {
        if isVertical { return CGSize(width: 44, height: session.showsControls ? 44 : 88) }
        return CGSize(width: 88, height: 44)
    }

    /// The open bar has less space. Thus, the hit area continues below it, into the safe area.
    private var overlap: CGFloat { !isVertical && session.showsControls ? 20 : 0 }

    var body: some View {
        Capsule()
            .fill(.gray)
            .brightness(isPressed ? 0.3 : 0)
            .frame(width: isVertical ? 5 : 40, height: isVertical ? 40 : 5)
            .offset(y: -overlap / 2)
            .frame(width: hitSize.width, height: hitSize.height)
            .contentShape(.rect)
            .hoverEffect(.highlight)
            .gesture(press)
            .padding(.bottom, -overlap)
            .accessibilityElement()
            .accessibilityLabel(session.showsControls ? "Hide Controls" : "Show Controls")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { session.showsControls.toggle() }
    }

    /// A tap changes the controls. A swipe shows or hides them, as on other handles of iOS.
    private var press: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isPressed) { _, isPressed, _ in isPressed = true }
            .onChanged { drag in
                if let shows = shows(after: drag), shows != session.showsControls { session.showsControls = shows }
            }
            .onEnded { drag in
                if shows(after: drag) == nil { session.showsControls.toggle() }
            }
    }

    private func shows(after drag: DragGesture.Value) -> Bool? {
        let distance = isVertical ? drag.translation.width : drag.translation.height
        return abs(distance) < Self.swipeDistance ? nil : distance < 0
    }
}
