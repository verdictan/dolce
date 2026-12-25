import SwiftUI

struct StandardModeNotice: View {
    private static let duration: Duration = .seconds(8)
    let isEncrypted: Bool
    let timing: Timing
    @State private var isVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var message: String {
        isEncrypted ? String(localized: "High Performance is not available. SSH encrypts this session.")
            : String(localized: "High Performance is not available. Only the login is encrypted.")
    }

    var body: some View {
        VStack {
            if isVisible {
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                    .glassEffect(.regular.tint(.black.opacity(0.7)), in: .rect(cornerRadius: 20))
                    .padding()
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            Spacer()
        }
        .allowsHitTesting(false)
        .animation(.default, value: isVisible)
        .task {
            AccessibilityNotification.Announcement(message).post()
            await timing.sleep(Self.duration)
            isVisible = false
        }
    }
}
