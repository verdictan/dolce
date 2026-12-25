import SwiftUI

struct GestureLessonCard: View {
    let lesson: GestureLesson
    let session: RemoteSession
    /// The space between the two parts of the keyboard is narrow.
    var isNarrow = false
    let close: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(spacing: 8) {
            if let step = lesson.step { LessonProgress(step: step, count: session.lessonCount, isDone: session.isLessonDone) }
            layout {
                illustration
                VStack(alignment: isStacked ? .center : .leading, spacing: 4) {
                    Text(lesson.title).font(.headline)
                    Text(lesson.detail).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                }
                .multilineTextAlignment(isStacked ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: isStacked ? .center : .leading)
            }
            buttons
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .frame(maxWidth: 440)
        .glassEffect(.regular.tint(.black.opacity(0.7)), in: .rect(cornerRadius: 24))
        .padding(.horizontal, isNarrow ? 8 : 16)
    }

    private var isStacked: Bool { isNarrow || lesson.step == nil || textSize.isAccessibilitySize }

    private var layout: AnyLayout {
        isStacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
    }

    @ViewBuilder private var illustration: some View {
        switch lesson {
        case .welcome: symbol("macbook.and.ipad")
        case .finished: symbol("checkmark.circle.fill")
        default:
            GestureDemo(lesson: lesson)
                .id(lesson)
                .opacity(session.isLessonDone ? 0 : 1)
                .overlay {
                    if session.isLessonDone { symbol("checkmark.circle.fill").transition(.scale(scale: 0.6).combined(with: .opacity)) }
                }
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 40)).foregroundStyle(.tint).accessibilityHidden(true)
    }

    @ViewBuilder private var buttons: some View {
        switch lesson {
        case .welcome:
            mainButton("Start", action: session.beginGestures)
            smallButton("Not Now", action: close)
        case .finished:
            mainButton("Go to Your Macs", action: close)
            smallButton("Keep Practicing", action: session.endGestureLessons)
        default:
            HStack {
                smallButton("End Practice", action: close)
                Spacer(minLength: 8)
                smallButton("Skip Step", action: session.skipLesson).disabled(session.isLessonDone)
            }
        }
    }

    private func mainButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.glassProminent).controlSize(.large).padding(.top, 8)
    }

    private func smallButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium)).frame(minWidth: 60, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .tint(.white)
    }
}

private struct LessonProgress: View {
    let step: Int
    let count: Int
    let isDone: Bool

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...count, id: \.self) { index in
                Capsule().fill(index < step || (index == step && isDone) ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(index == step ? 0.6 : 0.2)))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel(Text("\(step) of \(count)"))
    }
}

/// Fingers on a small screen that show the gesture.
private struct GestureDemo: View {
    private struct Pose: Equatable {
        var offset = CGSize.zero
        var isPressed = false
    }

    private static let fingerSize: CGFloat = 20
    let lesson: GestureLesson
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.14))
            content
            if reduceMotion {
                fingers(Pose())
            } else {
                Color.clear.phaseAnimator(poses) { _, pose in
                    fingers(pose)
                } animation: { _ in .easeInOut(duration: isTap ? 0.5 : 0.9) }
            }
        }
        .frame(width: 92, height: 64)
        .clipShape(.rect(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch lesson {
        case .scroll, .click, .openKeyboard:
            VStack(alignment: .leading, spacing: 8) {
                ForEach([60, 44, 52], id: \.self) { width in Capsule().fill(.white.opacity(0.25)).frame(width: width, height: 5) }
            }
        case .type, .slideOverKeys:
            HStack(spacing: 4) {
                ForEach(["f", "g", "h"], id: \.self) { key in
                    Text(verbatim: key)
                        .font(.system(size: 15))
                        .frame(width: 24, height: 32)
                        .background(.white.opacity(0.2), in: .rect(cornerRadius: 5))
                }
            }
        default: EmptyView()
        }
    }

    private func fingers(_ pose: Pose) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<(lesson == .scroll || lesson == .rightClick ? 2 : 1), id: \.self) { _ in
                Circle()
                    .fill(.tint)
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: Self.fingerSize, height: Self.fingerSize)
                    .scaleEffect(pose.isPressed ? 0.75 : 1)
                    .background {
                        Circle().stroke(.white.opacity(pose.isPressed ? 0.7 : 0), lineWidth: 2).scaleEffect(pose.isPressed ? 1.5 : 0.8)
                    }
            }
        }
        .offset(pose.offset)
    }

    private var isTap: Bool { ![.movePointer, .scroll, .slideOverKeys].contains(lesson) }

    private var poses: [Pose] {
        switch lesson {
        case .movePointer: [Pose(offset: CGSize(width: -28, height: 14)), Pose(offset: CGSize(width: 28, height: -14))]
        case .scroll: [Pose(offset: CGSize(width: 0, height: 16)), Pose(offset: CGSize(width: 0, height: -16))]
        case .slideOverKeys: [Pose(offset: CGSize(width: -30, height: 0)), Pose(offset: CGSize(width: 30, height: 0))]
        default: [Pose(), Pose(isPressed: true)]
        }
    }
}
