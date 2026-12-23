import SwiftUI

struct SessionControls: View {
    @Bindable var session: RemoteSession
    let close: () -> Void
    @AppStorage("controlsCorner") private var corner = ControlsCorner.bottomTrailing
    @AppStorage("showsControls") private var isExpanded = true
    @State private var dragOffset = CGSize.zero
    @State private var isShowingGestures = false
    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            GlassEffectContainer {
                VStack(alignment: corner.alignment.horizontal) {
                    if corner.isTop { bar(in: proxy.size) }
                    if session.isKeyboardVisible {
                        KeyRow(session: session)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectID("keys", in: glass)
                    }
                    if !corner.isTop { bar(in: proxy.size) }
                }
            }
            .offset(dragOffset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
        }
        .padding()
        .animation(reduceMotion ? nil : .snappy, value: isExpanded)
        .animation(reduceMotion ? nil : .snappy, value: session.isKeyboardVisible)
        .sheet(isPresented: $isShowingGestures) { GestureGuide(session: session) }
    }

    private func bar(in size: CGSize) -> some View {
        HStack(spacing: 0) {
            if isExpanded {
                GlassKey("Disconnect", symbolName: "xmark", action: close)
                GlassKey("Keyboard", symbolName: "keyboard", isOn: session.isKeyboardVisible) {
                    session.isKeyboardVisible.toggle()
                }
                ShortcutsMenu(session: session)
                OptionsMenu(session: session, corner: $corner) { isShowingGestures = true }
                GlassKey("Hide Controls", symbolName: corner.isLeading ? "chevron.left" : "chevron.right") {
                    session.isKeyboardVisible = false
                    isExpanded = false
                }
            } else {
                GlassKey("Show Controls", symbolName: "ellipsis") { isExpanded = true }
            }
        }
        .padding(.horizontal, isExpanded ? 4 : 0)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("bar", in: glass)
        .highPriorityGesture(moveGesture(in: size))
    }

    private func moveGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { dragOffset = $0.translation }
            .onEnded { drag in
                let end = drag.predictedEndTranslation
                let isTop = corner.isTop ? end.height < size.height / 2 : end.height < -size.height / 2
                let isLeading = corner.isLeading ? end.width < size.width / 3 : end.width < -size.width / 3
                withAnimation(reduceMotion ? nil : .snappy) {
                    corner = ControlsCorner(isTop: isTop, isLeading: isLeading)
                    dragOffset = .zero
                }
            }
    }
}
