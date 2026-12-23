import Foundation

extension GestureGuide {
    struct Item: Identifiable {
        let action: LocalizedStringResource
        let gesture: LocalizedStringResource
        let symbolName: String

        var id: String { action.key }

        init(_ action: LocalizedStringResource, _ gesture: LocalizedStringResource, _ symbolName: String) {
            self.action = action
            self.gesture = gesture
            self.symbolName = symbolName
        }
    }
}
