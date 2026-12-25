import SwiftUI
import WidgetKit

struct MacEntry: TimelineEntry {
    let date: Date
    let mac: MacEntity?
}

struct MacProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MacEntry { MacEntry(date: .now, mac: MacEntity(OfferedMac(id: UUID(), name: "Mac"))) }

    func snapshot(for choice: ChooseMacForWidget, in context: Context) async -> MacEntry {
        MacEntry(date: .now, mac: choice.mac ?? OfferedMacs.shared.read().first.map(MacEntity.init))
    }

    func timeline(for choice: ChooseMacForWidget, in context: Context) async -> Timeline<MacEntry> {
        Timeline(entries: [await snapshot(for: choice, in: context)], policy: .never)
    }
}

struct MacWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "com.verdictan.dolce.mac", intent: ChooseMacForWidget.self, provider: MacProvider()) { entry in
            MacWidgetView(mac: entry.mac).widgetURL(entry.mac.map { QuickConnect.link(to: $0.id) })
        }
        .configurationDisplayName("Connect to Mac")
        .description("Opens Dolce and connects to a saved Mac.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct MacWidgetView: View {
    let mac: MacEntity?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(mac.map { Text("Connect to \($0.name)") } ?? Text("Choose a Mac"))
            .containerBackground(for: .widget) { Color("AccentColor") }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "desktopcomputer").font(.title2)
            }
        case .accessoryRectangular:
            Label { name.font(.headline).lineLimit(2) } icon: { Image(systemName: "desktopcomputer") }
        default:
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: "desktopcomputer").font(.system(size: 34, weight: .medium)).widgetAccentable()
                Spacer(minLength: 0)
                name.font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                if mac != nil { Text("Connect").font(.subheadline).opacity(0.85) }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var name: Text { mac.map { Text(verbatim: $0.name) } ?? Text("Open Dolce and add a Mac") }
}
