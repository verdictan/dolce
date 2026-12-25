import Foundation
import Observation

/// The Mac that Siri, Spotlight, the Shortcuts app, a widget or the app icon asks for.
@MainActor
@Observable
final class QuickConnect {
    static let shared = QuickConnect()
    private nonisolated static let scheme = "dolce"

    private(set) var requested: UUID?

    func request(_ id: UUID) { requested = id }

    func request(_ link: URL) {
        guard link.scheme == Self.scheme, let id = UUID(uuidString: link.lastPathComponent) else { return }
        requested = id
    }

    func take() -> UUID? {
        defer { requested = nil }
        return requested
    }

    nonisolated static func link(to id: UUID) -> URL { URL(string: "\(scheme)://connect/\(id.uuidString)")! }
}
