import SwiftUI
import WidgetKit

/// PLACEHOLDER — replaced by the widget.
@main
struct EveryEarthquakeWidgets: WidgetBundle {
    var body: some Widget { LatestQuakesWidget() }
}

struct LatestQuakesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedSettings.widgetKind, provider: Provider()) { _ in Text("Quakes") }
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct Provider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .atEnd))
    }
}
