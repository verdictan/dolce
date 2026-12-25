import SwiftUI

/// A fast copy shows no progress.
struct FileExchangeNotice: View {
    private static let progressDelay: Duration = .milliseconds(700)
    let files: FileExchange
    let timing: Timing
    let paste: () -> Void
    @State private var showsProgress = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            ZStack {
                switch files.notice {
                case .fromMac(let fraction) where showsProgress: progress("Copying from the Mac", fraction).transition(transition)
                case .toMac(let fraction) where showsProgress: progress("Copying to the Mac", fraction).transition(transition)
                case .copied(let count): copied(count).transition(transition)
                case .readyToPaste: readyToPaste.transition(transition)
                default: EmptyView()
                }
            }
            .padding()
            Spacer()
        }
        .animation(.easeOut(duration: 0.25), value: files.notice == nil)
        .animation(.easeOut(duration: 0.25), value: showsProgress)
        .task(id: files.isActive) {
            showsProgress = false
            guard files.isActive else { return }
            await timing.sleep(Self.progressDelay)
            if !Task.isCancelled { showsProgress = true }
        }
        .sensoryFeedback(trigger: files.notice) { _, notice in
            switch notice {
            case .copied, .readyToPaste: .success
            default: nil
            }
        }
    }

    private var transition: AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)) }

    private func progress(_ title: LocalizedStringKey, _ fraction: Double) -> some View {
        HStack(spacing: 16) {
            ProgressView(value: fraction) { Text(title).font(.subheadline) }.frame(maxWidth: 220)
            Button("Cancel", role: .cancel, action: files.cancel).foregroundStyle(.white).frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(.black.opacity(0.7)), in: .rect(cornerRadius: 24))
    }

    private var readyToPaste: some View {
        HStack(spacing: 16) {
            Text("The shared content is on the clipboard of the Mac.").font(.subheadline).frame(maxWidth: 260)
            Button("Paste", action: paste).fontWeight(.semibold).frame(minHeight: 44)
            Button("Close", systemImage: "xmark", action: files.dismissNotice).labelStyle(.iconOnly).frame(minWidth: 30, minHeight: 44)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(.black.opacity(0.7)), in: .rect(cornerRadius: 24))
    }

    private func copied(_ count: Int) -> some View {
        let message = AttributedString(localized: "^[\(count) item](inflect: true) copied")
        return Label { Text(message) } icon: { Image(systemName: "checkmark") }
            .font(.subheadline)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .glassEffect(.regular.tint(.black.opacity(0.7)), in: .capsule)
            .allowsHitTesting(false)
            .onAppear { AccessibilityNotification.Announcement(message).post() }
    }
}
