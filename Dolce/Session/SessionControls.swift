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
                    KeyRow(session: session)
                        .frame(height: SessionLayout.keyRowHeight)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                } else if hasSideControls(proxy) {
                    sideControls.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                } else {
                    bar.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.3), value: session.showsControls)
    }

    private func hasSideControls(_ proxy: GeometryProxy) -> Bool {
        let insets = proxy.safeAreaInsets
        return SessionLayout.hasSideControls(in: CGSize(
            width: proxy.size.width + insets.leading + insets.trailing,
            height: proxy.size.height + insets.top + insets.bottom
        ))
    }

    /// The controls come out of the handle.
    private var actionsTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8, anchor: .bottom))
    }

    private var bar: some View {
        VStack(spacing: 0) {
            if session.showsControls {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: sizeClass == .regular ? 44 : 24) { actions(hasTrackpadSwitch: false) }
                        .labelStyle(.titleAndIcon)
                    HStack(spacing: 24) { actions(hasTrackpadSwitch: false) }
                        .labelStyle(.titleOnly)
                    HStack(spacing: 36) { actions(hasTrackpadSwitch: false) }
                        .labelStyle(.iconOnly)
                }
                .padding(.horizontal, 22)
                .glassEffect(.regular.tint(.black.opacity(0.55)), in: .capsule)
                .transition(actionsTransition)
            }
            ControlsHandle(session: session, isVertical: false)
        }
    }

    private var sideControls: some View {
        VStack(spacing: 8) {
            if session.showsControls {
                actions(hasTrackpadSwitch: true)
                    .labelStyle(.iconOnly)
                    .transition(actionsTransition)
            }
            ControlsHandle(session: session, isVertical: true)
        }
        .frame(width: SessionLayout.sideWidth)
    }

    private func actions(hasTrackpadSwitch: Bool) -> some View {
        SessionActions(session: session, hasTrackpadSwitch: hasTrackpadSwitch, close: close)
    }
}
