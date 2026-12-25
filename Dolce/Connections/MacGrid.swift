import SwiftUI

/// Nine Macs fill one page. More Macs scroll.
struct MacGrid: View {
    private static let side = 3
    private static let smallestCard: CGFloat = 140

    let macs: [SavedMac]
    let nearby: [SavedMac.Address]
    let pictures: MacPictures
    let open: (SavedMac) -> Void
    let setUp: (SavedMac.Address) -> Void
    let edit: (SavedMac) -> Void
    let delete: (SavedMac) -> Void
    @ScaledMetric private var captionHeight: CGFloat = 76
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var spacing: CGFloat { sizeClass == .regular ? 24 : 12 }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: spacing) {
                    if !macs.isEmpty {
                        LazyVGrid(columns: columns(in: proxy.size), spacing: spacing) {
                            ForEach(macs) { mac in
                                MacCard(
                                    mac: mac, pictures: pictures, open: { open(mac) }, edit: { edit(mac) }, delete: { delete(mac) }
                                )
                            }
                        }
                    }
                    if !nearby.isEmpty { NearbyMacs(addresses: nearby, setUp: setUp).frame(maxWidth: 480) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(reduceMotion ? nil : .default, value: macs.map(\.id))
        .animation(reduceMotion ? nil : .default, value: nearby)
    }

    private func columns(in size: CGSize) -> [GridItem] {
        guard !typeSize.isAccessibilitySize else { return [GridItem(.flexible(maximum: 480))] }
        let side = CGFloat(Self.side)
        let widthPart = (size.width - 32 - (side - 1) * spacing) / side
        let heightPart = (size.height - 24 - (side - 1) * spacing) / side - captionHeight
        let width = max(1, min(widthPart, max(Self.smallestCard, heightPart * MacScreen.ratio)))
        return Array(repeating: GridItem(.fixed(width), spacing: spacing, alignment: .top), count: Self.side)
    }
}
