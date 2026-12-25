import AppIntents

struct MacEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mac"
    static let defaultQuery = MacEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "desktopcomputer"))
    }

    init(_ mac: OfferedMac) { (id, name) = (mac.id, mac.name) }
}

struct MacEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [MacEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func entities(matching text: String) async throws -> [MacEntity] {
        try await suggestedEntities().filter { $0.name.localizedStandardContains(text) }
    }

    func suggestedEntities() async throws -> [MacEntity] { OfferedMacs.shared.read().map(MacEntity.init) }

    func defaultResult() async -> MacEntity? { OfferedMacs.shared.read().first.map(MacEntity.init) }
}
