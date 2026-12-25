import SwiftUI

struct GestureLessonCard: View {
    let lesson: GestureLesson
    let session: RemoteSession
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            if let step = lesson.step {
                Text("\(step) of \(GestureLesson.stepCount)").font(.caption).foregroundStyle(.secondary)
                GestureDemo(lesson: lesson).id(lesson)
            }
            Text(lesson.title).font(.headline)
            Text(lesson.detail).font(.subheadline).foregroundStyle(.secondary)
            if lesson == .finished {
                Button("Go to Your Macs", action: close).buttonStyle(.glassProminent).controlSize(.large).padding(.top, 8)
                smallButton("Keep Practicing", action: session.endGestureLessons)
            } else {
                smallButton("Skip", action: session.skipGestureLessons)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .frame(maxWidth: 360)
        .glassEffect(.regular.tint(.black.opacity(0.7)), in: .rect(cornerRadius: 20))
        .padding(.horizontal)
    }

    private func smallButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.borderless).frame(minWidth: 60, minHeight: 44)
    }
}

/// Fingers that show the gesture.
private struct GestureDemo: View {
    private struct Pose: Equatable {
        var offset = CGSize.zero
        var scale: CGFloat = 1
    }

    private static let fingerSize: CGFloat = 26
    let lesson: GestureLesson
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            keys
            if reduceMotion {
                fingers
            } else {
                fingers.phaseAnimator(poses) { fingers, pose in
                    fingers.scaleEffect(pose.scale).offset(pose.offset)
                } animation: { _ in .easeInOut(duration: isTap ? 0.5 : 0.9) }
            }
        }
        .frame(width: 150, height: 58)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var keys: some View {
        switch lesson {
        case .openKeyboard: Image(systemName: "keyboard").font(.system(size: 34)).foregroundStyle(.white)
        case .type, .slideOverKeys:
            HStack(spacing: 5) {
                ForEach(["d", "f", "g", "h"], id: \.self) { key in
                    Text(key).frame(width: 32, height: 38).background(.white.opacity(0.2), in: .rect(cornerRadius: 6))
                }
            }
        default: EmptyView()
        }
    }

    private var fingers: some View {
        HStack(spacing: 8) {
            ForEach(0..<(lesson == .scroll || lesson == .rightClick ? 2 : 1), id: \.self) { _ in
                Circle()
                    .fill(.tint.opacity(0.75))
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: Self.fingerSize, height: Self.fingerSize)
            }
        }
    }

    private var isTap: Bool { ![.movePointer, .scroll, .slideOverKeys].contains(lesson) }

    private var poses: [Pose] {
        switch lesson {
        case .movePointer: [Pose(offset: CGSize(width: -45, height: 14)), Pose(offset: CGSize(width: 45, height: -14))]
        case .scroll: [
            Pose(offset: CGSize(width: 0, height: 15)), Pose(offset: CGSize(width: 0, height: -15)), Pose(),
            Pose(offset: CGSize(width: -40, height: 0)), Pose(offset: CGSize(width: 40, height: 0)), Pose(),
        ]
        case .slideOverKeys: [Pose(offset: CGSize(width: -55, height: 0)), Pose(offset: CGSize(width: 55, height: 0))]
        case .type: [Pose(offset: CGSize(width: 19, height: 0)), Pose(offset: CGSize(width: 19, height: 0), scale: 0.7)]
        case .click, .rightClick, .openKeyboard, .finished: [Pose(), Pose(scale: 0.7)]
        }
    }
}
