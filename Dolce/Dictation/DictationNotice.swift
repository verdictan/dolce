import SwiftUI

struct DictationNotice: View {
    @Bindable var dictation: Dictation

    var body: some View {
        VStack {
            if dictation.isOn {
                HStack(spacing: 16) {
                    Group {
                        switch dictation.phase {
                        case .listening where !dictation.heard.isEmpty: Text(verbatim: dictation.heard).truncationMode(.head)
                        case .listening: Label("Speak now", systemImage: "waveform")
                        default: ProgressView().accessibilityLabel("Getting ready")
                        }
                    }
                    .font(.subheadline)
                    .lineLimit(2)
                    .frame(maxWidth: 320)
                    .fixedSize(horizontal: false, vertical: true)
                    Button("Stop", action: dictation.stop).foregroundStyle(.white).frame(minHeight: 44)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
                .glassEffect(.regular.tint(.black.opacity(0.7)), in: .rect(cornerRadius: 24))
                .transition(.opacity)
            }
            Spacer()
        }
        .padding()
        .animation(.easeOut(duration: 0.2), value: dictation.isOn)
        .sensoryFeedback(.start, trigger: dictation.phase) { $1 == .listening }
        .alert("Cannot Dictate", item: $dictation.failure) { _ in
            Button("OK") {}
        } message: {
            Text($0)
        }
    }
}
