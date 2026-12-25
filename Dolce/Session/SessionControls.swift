import SwiftUI

struct SessionControls: View {
    let session: RemoteSession
    let close: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            Group {
                if session.isKeyboardVisible {
                    if let halves = SessionLayout.keyboardHalves(in: windowSize(proxy), insets: session.layoutInsets) {
                        splitKeyboard(halves)
                    } else {
                        fullKeyboard(height: SessionLayout.keyboardHeight(width: proxy.size.width))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                } else if hasSideControls(proxy) {
                    ZStack {
                        lessonCard.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        sideControls
                            .frame(maxHeight: .infinity)
                            .overlay(alignment: .bottom) {
                                if !session.showsControls { KeyboardButton(session: session).labelStyle(.iconOnly) }
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .offset(x: proxy.safeAreaInsets.trailing - session.layoutInsets.right)
                    }
                } else {
                    VStack(spacing: 12) {
                        lessonCard
                        bar
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.3), value: session.showsControls)
        .animation(.easeOut(duration: 0.25), value: session.gestureLesson)
        .animation(.snappy(duration: 0.25), value: session.isLessonDone)
        .sensoryFeedback(.success, trigger: session.isLessonDone) { $1 }
        .onAppear(perform: session.desktopShown)
    }

    private func fullKeyboard(height: CGFloat) -> some View {
        VStack(spacing: 12) {
            lessonCard
            keyboard(halves: nil).frame(height: height)
        }
    }

    private func splitKeyboard(_ halves: SessionLayout.KeyboardHalves) -> some View {
        keyboard(halves: halves)
            .overlay(alignment: .bottomLeading) {
                lessonCard(isNarrow: true)
                    .frame(width: halves.right.minX - halves.left.maxX)
                    .padding(.bottom, 12)
                    .padding(.leading, halves.left.maxX)
            }
            .ignoresSafeArea()
    }

    private var lessonCard: some View { lessonCard(isNarrow: false) }

    @ViewBuilder private func lessonCard(isNarrow: Bool) -> some View {
        if let lesson = session.gestureLesson {
            GestureLessonCard(lesson: lesson, session: session, isNarrow: isNarrow, close: close).transition(.opacity)
        }
    }

    private func keyboard(halves: SessionLayout.KeyboardHalves?) -> some View {
        MacKeyboard(session: session, halves: halves, letters: session.letterLayout, stickyModifiers: session.stickyModifiers, isDictating: session.dictation.isOn)
    }

    private func hasSideControls(_ proxy: GeometryProxy) -> Bool { SessionLayout.hasSideControls(in: windowSize(proxy)) }

    private func windowSize(_ proxy: GeometryProxy) -> CGSize {
        let insets = proxy.safeAreaInsets
        return CGSize(
            width: proxy.size.width + insets.leading + insets.trailing,
            height: proxy.size.height + insets.top + insets.bottom
        )
    }

    /// The controls come out of the handle.
    private var actionsTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8, anchor: .bottom))
    }

    private var bar: some View {
        VStack(spacing: 0) {
            if session.showsControls {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: sizeClass == .regular ? 44 : 24) { actions }
                        .labelStyle(.titleAndIcon)
                    HStack(spacing: 24) { actions }
                        .labelStyle(.titleOnly)
                    HStack(spacing: 36) { actions }
                        .labelStyle(.iconOnly)
                }
                .padding(.horizontal, 22)
                .glassEffect(.regular.tint(.black.opacity(0.55)), in: .capsule)
                .transition(actionsTransition)
            }
            ControlsHandle(session: session, isVertical: false)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    if !session.showsControls { KeyboardButton(session: session).labelStyle(.iconOnly).padding(.trailing, 20) }
                }
        }
    }

    private var sideControls: some View {
        VStack(spacing: 8) {
            if session.showsControls {
                actions
                    .labelStyle(.iconOnly)
                    .transition(actionsTransition)
            }
            ControlsHandle(session: session, isVertical: true)
        }
        .frame(width: SessionLayout.sideWidth)
    }

    private var actions: some View { SessionActions(session: session, close: close) }
}
