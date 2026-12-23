import SwiftUI

struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                ForEach(0..<count, id: \.self) { index in
                    Circle()
                        .fill(index == current ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                        .frame(width: 7, height: 7)
                }
            }
            Text("\(current + 1) of \(count)").font(.footnote).foregroundStyle(.secondary)
        }
        .animation(.easeOut(duration: 0.2), value: current)
        .accessibilityElement()
        .accessibilityLabel("Mac \(current + 1) of \(count)")
    }
}
