import SwiftUI
import WidgetKit

@main
struct EveryEarthquakeWidgets: WidgetBundle {
    var body: some Widget { LatestQuakesWidget() }
}

/// The newest quakes at or above the person's alert magnitude: the latest one small, the latest three medium.
struct LatestQuakesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedSettings.widgetKind, provider: Provider()) { entry in
            LatestQuakesView(entry: entry)
        }
        .configurationDisplayName("Latest Quakes")
        .description("The newest quakes at or above your alert magnitude.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LatestQuakesEntry: TimelineEntry, Sendable {
    let date: Date
    let minMagnitude: Double
    let content: LatestQuakesContent
}

struct Provider: TimelineProvider {
    typealias Entry = LatestQuakesEntry

    func placeholder(in context: Context) -> Entry { .sample(at: .now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (Entry) -> Void) {
        completion(.sample(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<Entry>) -> Void) {
        Task {
            let now = Date.now
            let minMagnitude = SharedSettings.alertMagnitude
            let fetched = try? await APIClient.shared.earthquakes(LatestQuakesSelection.query(minMagnitude: minMagnitude))
            let latest = fetched.map { LatestQuakesSelection.latest($0) }
            if let latest {
                LastGoodStore.save(LatestQuakesSnapshot(minMagnitude: minMagnitude, quakes: latest))
            }
            let lastGood = latest == nil ? LastGoodStore.load() : nil
            let content = LatestQuakesSelection.content(fetched: latest, lastGood: lastGood, minMagnitude: minMagnitude)
            let entries = LatestQuakesSelection.tickDates(from: now).map {
                Entry(date: $0, minMagnitude: minMagnitude, content: content)
            }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(LatestQuakesSelection.refreshInterval))))
        }
    }
}

/// The widget's own copy of its last good result, so a failed refresh keeps showing quakes.
/// Kept in the extension's own defaults: the app group's settings belong to the app.
enum LastGoodStore {
    private static let key = "widget.lastGood"

    static func load() -> LatestQuakesSnapshot? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(LatestQuakesSnapshot.self, from: $0) }
    }

    static func save(_ snapshot: LatestQuakesSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

extension LatestQuakesEntry {
    /// Real USGS events with times shifted to just before `date`, for the gallery and placeholders.
    static func sample(at date: Date) -> LatestQuakesEntry {
        func ago(_ minutes: Double) -> Int64 { Int64((date.timeIntervalSince1970 - minutes * 60) * 1000) }
        return LatestQuakesEntry(date: date, minMagnitude: 4, content: .quakes([
            WidgetQuake(id: "us7000u63y", magnitude: 5.7, place: "46 km ENE of Ossora, Russia", time: ago(12)),
            WidgetQuake(id: "us7000u61t", magnitude: 5.4, place: "73 km ENE of Dingxi, China", time: ago(134)),
            WidgetQuake(id: "ci41581512", magnitude: 4.5, place: "7 km WSW of Manhattan Beach, CA", time: ago(540)),
        ]))
    }
}

#Preview("Small", as: .systemSmall) {
    LatestQuakesWidget()
} timeline: {
    LatestQuakesEntry.sample(at: .now)
    LatestQuakesEntry(date: .now, minMagnitude: 4, content: .empty)
    LatestQuakesEntry(date: .now, minMagnitude: 4, content: .unreachable)
}

#Preview("Medium", as: .systemMedium) {
    LatestQuakesWidget()
} timeline: {
    LatestQuakesEntry.sample(at: .now)
    LatestQuakesEntry(date: .now, minMagnitude: 2.5, content: .empty)
    LatestQuakesEntry(date: .now, minMagnitude: 0, content: .unreachable)
}
