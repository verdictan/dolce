import AppIntents

struct ConnectToMac: AppIntent {
    static let title: LocalizedStringResource = "Connect to Mac"
    static let description = IntentDescription("Opens Dolce and connects to a saved computer.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Mac") var computer: MacEntity

    static var parameterSummary: some ParameterSummary { Summary("Connect to \(\.$computer)") }

    init() {}

    init(_ mac: MacEntity) { computer = mac }

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickConnect.shared.request(computer.id)
        return .result()
    }
}
