struct PointerButtons: OptionSet, Sendable {
    let rawValue: UInt8
    static let left = Self(rawValue: 1)
    static let middle = Self(rawValue: 2)
    static let right = Self(rawValue: 4)

    /// In the Apple dialect, the Mac reads the middle bit as the right bit, and the right bit as the middle bit.
    var inAppleOrder: Self {
        var swapped = subtracting([.middle, .right])
        if contains(.middle) { swapped.insert(.right) }
        if contains(.right) { swapped.insert(.middle) }
        return swapped
    }
}
