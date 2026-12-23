import SwiftUI

struct ControlBar: View {
    let session: RemoteSession
    @Binding var corner: ControlsCorner
    @Binding var isExpanded: Bool
    let glass: Namespace.ID
    let close: () -> Void
    let showGestures: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if isExpanded {
                GlassKey("Disconnect", symbolName: "xmark", action: close)
                GlassKey(
                    "Keyboard", symbolName: "keyboard", isOn: session.isKeyboardVisible, action: toggleKeyboard
                )
                ShortcutsMenu(session: session)
                OptionsMenu(session: session, corner: $corner, showGestures: showGestures)
                GlassKey(
                    "Hide Controls", symbolName: corner.isLeading ? "chevron.left" : "chevron.right", action: hide
                )
            } else {
                GlassKey("Show Controls", symbolName: "ellipsis") { isExpanded = true }
            }
        }
        .padding(.horizontal, isExpanded ? 4 : 0)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("bar", in: glass)
    }

    private func toggleKeyboard() {
        session.isKeyboardVisible.toggle()
    }

    private func hide() {
        session.isKeyboardVisible = false
        isExpanded = false
    }
}
