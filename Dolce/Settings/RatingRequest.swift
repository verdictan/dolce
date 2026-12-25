import Foundation

/// Decides when Dolce asks for a rating: after some good sessions, and one time for each version.
struct RatingRequest {
    static let minimumDuration: Duration = .seconds(120)
    private static let sessionCount = 3
    private static let countKey = "goodSessions"
    private static let versionKey = "ratingVersion"

    let defaults: UserDefaults
    var version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    func countSession() { defaults.set(defaults.integer(forKey: Self.countKey) + 1, forKey: Self.countKey) }

    /// The result is true only one time.
    func take() -> Bool {
        guard defaults.integer(forKey: Self.countKey) >= Self.sessionCount, defaults.string(forKey: Self.versionKey) != version else { return false }
        defaults.set(version, forKey: Self.versionKey)
        defaults.set(0, forKey: Self.countKey)
        return true
    }
}
