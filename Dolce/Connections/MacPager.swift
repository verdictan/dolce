import SwiftUI

struct MacPager: View {
    private static let smallestMargin: CGFloat = 40
    private static let widthForHeight: CGFloat = 0.91

    let pages: [MacPage]
    let pictures: MacPictures
    @Binding var current: MacPage.ID?
    let open: (MacPage) -> Void
    let edit: (SavedMac) -> Void
    let delete: (SavedMac) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shownIndex: Int { pages.firstIndex { $0.id == current } ?? 0 }

    var body: some View {
        VStack {
            GeometryReader { proxy in
                let width = max(1, min(proxy.size.width - 2 * Self.smallestMargin, proxy.size.height * Self.widthForHeight))
                ScrollView(.horizontal) {
                    LazyHStack(spacing: sizeClass == .regular ? 80 : 24) {
                        ForEach(pages) { page in
                            MacPageView(page: page, pictures: pictures, open: { select(page) }, edit: edit, delete: delete)
                                .frame(width: width)
                                .compositingGroup()
                                .scrollTransition(.interactive, axis: .horizontal) { [reduceMotion] page, phase in
                                    page
                                        .opacity(phase.isIdentity ? 1 : 0.5)
                                        .scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94)
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $current)
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, (proxy.size.width - width) / 2, for: .scrollContent)
            }
            if pages.count > 1 {
                PageDots(count: pages.count, current: shownIndex)
                    .accessibilityAdjustableAction { direction in
                        show(shownIndex + (direction == .increment ? 1 : -1))
                    }
                    .padding(.bottom, 24)
            }
        }
        .animation(reduceMotion ? nil : .default, value: pages.map(\.id))
    }

    /// A tap on a Mac at the edge of the screen shows that Mac first.
    private func select(_ page: MacPage) {
        guard page.id != pages[shownIndex].id else { return open(page) }
        withAnimation(reduceMotion ? nil : .snappy) { current = page.id }
    }

    private func show(_ index: Int) {
        guard pages.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { current = pages[index].id }
    }
}
