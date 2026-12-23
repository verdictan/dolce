import SwiftUI

struct SessionControls: View {
    let session: RemoteSession
    let close: () -> Void
    @AppStorage("controlsCorner") private var corner = ControlsCorner.bottomTrailing
    @AppStorage("showsControls") private var isExpanded = true
    @GestureState private var dragOffset = CGSize.zero
    @State private var isShowingGestures = false
    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDragging: Bool { dragOffset != .zero }

    var body: some View {
        GeometryReader { proxy in
            let bar = ControlBar(
                session: session, corner: $corner, isExpanded: $isExpanded, glass: glass, close: close
            ) { isShowingGestures = true }
                .highPriorityGesture(moveGesture(in: proxy.size))
            GlassEffectContainer {
                VStack(alignment: corner.alignment.horizontal) {
                    if corner.isTop { bar }
                    if session.isKeyboardVisible {
                        KeyRow(session: session)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectID("keys", in: glass)
                    }
                    if !corner.isTop { bar }
                }
            }
            .offset(dragOffset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
            .animation(isDragging || reduceMotion ? nil : .snappy, value: isDragging)
        }
        .padding()
        .animation(reduceMotion ? nil : .snappy, value: isExpanded)
        .animation(reduceMotion ? nil : .snappy, value: session.isKeyboardVisible)
        .sheet(isPresented: $isShowingGestures) { GestureGuide(session: session) }
    }

    private func moveGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($dragOffset) { drag, offset, _ in offset = drag.translation }
            .onEnded { drag in
                let end = drag.predictedEndTranslation
                let isTop = corner.isTop ? end.height < size.height / 2 : end.height < -size.height / 2
                let isLeading = corner.isLeading ? end.width < size.width / 3 : end.width < -size.width / 3
                withAnimation(reduceMotion ? nil : .snappy) {
                    corner = ControlsCorner(isTop: isTop, isLeading: isLeading)
                }
            }
    }
}
