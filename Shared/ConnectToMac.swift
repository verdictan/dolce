import AppIntents

struct ConnectToMac: AppIntent {
    static let title: LocalizedStringResource = "Connect to Mac"
    static let description = IntentDescription("Opens Dolce and connects to a saved Mac.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Mac") var mac: MacEntity

    static var parameterSummary: some ParameterSummary { Summary("Connect to \(\.$mac)") }

    init() {}

    init(mac: MacEntity) { self.mac = mac }

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickConnect.shared.request(mac.id)
        return .result()
    }
}
