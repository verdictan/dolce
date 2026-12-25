import AppIntents

struct ChooseMacForWidget: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a Mac"

    @Parameter(title: "Mac") var mac: MacEntity?
}

struct ChooseMacForControl: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a Mac"

    @Parameter(title: "Mac") var mac: MacEntity?
}
