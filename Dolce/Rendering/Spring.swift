import Foundation

/// A critically damped spring that pulls a value to zero.
struct Spring {
    private static let response = 0.35
    private static let frequency = 2 * Double.pi / response

    var value: Double
    var velocity = 0.0

    mutating func step(_ time: TimeInterval) {
        let pull = velocity + Self.frequency * value
        let remaining = exp(-Self.frequency * time)
        value = (value + pull * time) * remaining
        velocity = (velocity - Self.frequency * pull * time) * remaining
    }

    func isStill(within tolerance: Double) -> Bool {
        abs(value) < tolerance && abs(velocity) < tolerance * Self.frequency
    }
}
