import Foundation

enum PointerMode: String, CaseIterable, Identifiable {
    case trackpad, touch

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .trackpad: "Trackpad"
        case .touch: "Direct Touch"
        }
    }

    var symbolName: String {
        switch self {
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .touch: "hand.tap"
        }
    }

    var summary: LocalizedStringResource {
        switch self {
        case .trackpad: "The full screen is a trackpad. Your finger moves the pointer from its position."
        case .touch: "The pointer goes to the point that you touch."
        }
    }

    var gestures: [GestureGuide.Item] {
        let shared: [GestureGuide.Item] = [
            .init("Scroll", "Drag two fingers", "arrow.up.and.down"),
            .init("Zoom", "Pinch", "plus.magnifyingglass"),
            .init("Move the zoomed picture", "Drag three fingers", "hand.draw")
        ]
        return switch self {
        case .trackpad: [
            .init("Move the pointer", "Drag one finger", "cursorarrow.motionlines"),
            .init("Click", "Tap", "cursorarrow.click"),
            .init("Right-click", "Tap with two fingers", "contextualmenu.and.cursorarrow"),
            .init("Drag an object", "Hold, then drag", "cursorarrow.and.square.on.square.dashed")
        ] + shared
        case .touch: [
            .init("Click", "Tap", "cursorarrow.click"),
            .init("Right-click", "Hold, or tap with two fingers", "contextualmenu.and.cursorarrow"),
            .init("Drag an object", "Drag one finger", "cursorarrow.and.square.on.square.dashed")
        ] + shared
        }
    }
}
