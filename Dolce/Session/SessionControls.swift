import SwiftUI

struct SessionControls: View {
    @Bindable var session: RemoteSession
    let close: () -> Void
    @State private var isExpanded = false

    var body: some View {
        HStack(spacing: 8) {
            if isExpanded || session.isKeyboardVisible {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(ModifierKey.allCases) { modifier in
                            KeyButton(
                                title: modifier.title, symbolName: modifier.symbolName,
                                isOn: session.stickyModifiers.contains(modifier)
                            ) { session.toggleSticky(modifier) }
                        }
                        Divider().frame(height: 24)
                        KeyButton(title: "Escape", symbolName: "escape") { session.press(Keysym.escape) }
                        KeyButton(title: "Tab", symbolName: "arrow.right.to.line") { session.press(Keysym.tab) }
                        KeyButton(title: "Left", symbolName: "arrow.left") { session.press(Keysym.left) }
                        KeyButton(title: "Down", symbolName: "arrow.down") { session.press(Keysym.down) }
                        KeyButton(title: "Up", symbolName: "arrow.up") { session.press(Keysym.up) }
                        KeyButton(title: "Right", symbolName: "arrow.right") { session.press(Keysym.right) }
                    }
                    .padding(.horizontal, 8)
                }
                .scrollIndicators(.hidden)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 520)
                .glassEffect(.regular.interactive(), in: .capsule)

                HStack(spacing: 4) {
                    KeyButton(title: "Keyboard", symbolName: "keyboard", isOn: session.isKeyboardVisible) {
                        session.isKeyboardVisible.toggle()
                    }
                    SessionMenu(session: session, close: close)
                    KeyButton(title: "Hide Controls", symbolName: "chevron.right") {
                        session.isKeyboardVisible = false
                        isExpanded = false
                    }
                }
                .padding(.horizontal, 6)
                .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                KeyButton(title: "Show Controls", symbolName: "ellipsis") { isExpanded = true }
                    .glassEffect(.regular.interactive(), in: .circle)
                    .opacity(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(12)
        .animation(.snappy(duration: 0.2), value: isExpanded)
    }
}

private struct KeyButton: View {
    let title: LocalizedStringResource
    let symbolName: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(systemName: symbolName) }
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SessionMenu: View {
    @Bindable var session: RemoteSession
    let close: () -> Void

    var body: some View {
        Menu {
            Section("Shortcuts") {
                shortcut("Spotlight", "magnifyingglass", Keysym.space, [.command])
                shortcut("Switch App", "square.on.square", Keysym.tab, [.command])
                shortcut("Mission Control", "rectangle.3.group", Keysym.up, [.control])
                shortcut("Lock Screen", "lock", 0x71, [.control, .command])
            }
            Section {
                Button("Send Clipboard to Mac", systemImage: "doc.on.clipboard") {
                    if let text = UIPasteboard.general.string { session.sendClipboard(text) }
                }
                Button("Fit to Screen", systemImage: "arrow.down.right.and.arrow.up.left") {
                    session.display?.resetZoom()
                }
                Picker("Pointer", systemImage: "cursorarrow", selection: $session.pointerMode) {
                    ForEach(PointerMode.allCases) { mode in
                        Label { Text(mode.title) } icon: { Image(systemName: mode.symbolName) }
                    }
                }
                .pickerStyle(.menu)
                if !session.mac.usesHighPerformance {
                    Toggle("Wide Color (P3)", systemImage: "paintpalette", isOn: $session.usesWideColor)
                }
            }
            Button("Disconnect", systemImage: "xmark.circle", role: .destructive, action: close)
        } label: {
            Label("Session Menu", systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func shortcut(
        _ title: LocalizedStringKey, _ symbolName: String, _ keysym: UInt32, _ modifiers: [ModifierKey]
    ) -> some View {
        Button(title, systemImage: symbolName) { session.press(keysym, with: modifiers) }
    }
}
