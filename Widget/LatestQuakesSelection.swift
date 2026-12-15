import Foundation

/// The few fields the widget shows. Small and `Codable`, so the last good result survives a failed refresh.
struct WidgetQuake: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let magnitude: Double?
    let place: String
    /// Origin time, epoch milliseconds (UTC).
    let time: Int64

    init(id: String, magnitude: Double?, place: String, time: Int64) {
        self.id = id
        self.magnitude = magnitude
        self.place = place
        self.time = time
    }

    init(_ quake: Quake) {
        self.init(id: quake.id, magnitude: quake.magnitude, place: quake.displayPlace, time: quake.time)
    }

    var date: Date { Date(timeIntervalSince1970: TimeInterval(time) / 1000) }
    var band: Band { Band(magnitude: magnitude) }
}

/// What one refresh of the widget shows.
enum LatestQuakesContent: Equatable, Sendable {
    /// The newest quakes, newest first. Never empty.
    case quakes([WidgetQuake])
    /// The request worked and nothing is at or above the magnitude.
    case empty
    /// The request failed and there is no earlier result for this magnitude.
    case unreachable
}

/// The last result the widget fetched, with the magnitude it was fetched for.
struct LatestQuakesSnapshot: Codable, Equatable, Sendable {
    let minMagnitude: Double
    let quakes: [WidgetQuake]
}

/// The widget's pure logic: what to ask for, what to keep, and the words around it. No WidgetKit types,
/// so it stays testable outside the extension.
enum LatestQuakesSelection {
    static let shownCount = 3
    static let refreshInterval: TimeInterval = 30 * 60
    /// "How long ago" ticks once a minute between refreshes.
    static let tickInterval: TimeInterval = 60

    /// A week of history from M4 up, otherwise a day (USGS logs about 350 quakes a day worldwide).
    static func coversWeek(minMagnitude: Double) -> Bool { minMagnitude >= 4 }

    static func query(minMagnitude: Double) -> QuakeQuery {
        QuakeQuery(
            interval: coversWeek(minMagnitude: minMagnitude) ? "P7D" : "P1D",
            minMagnitude: minMagnitude > 0 ? minMagnitude : nil,
            type: "earthquake",
            sort: .time,
            count: 30
        )
    }

    /// Folds duplicate network reports together and keeps the newest `limit`, newest first.
    static func latest(_ quakes: [Quake], limit: Int = shownCount) -> [WidgetQuake] {
        DuplicateMerger.merge(quakes)
            .map(\.primary)
            .sorted { $0.time != $1.time ? $0.time > $1.time : $0.id < $1.id }
            .prefix(limit)
            .map(WidgetQuake.init)
    }

    /// The content for a refresh: the fetched quakes when the request worked, else the last good result
    /// for the same magnitude, else the unreachable state.
    static func content(fetched: [WidgetQuake]?, lastGood: LatestQuakesSnapshot?, minMagnitude: Double) -> LatestQuakesContent {
        if let fetched {
            return fetched.isEmpty ? .empty : .quakes(fetched)
        }
        if let lastGood, lastGood.minMagnitude == minMagnitude, !lastGood.quakes.isEmpty {
            return .quakes(lastGood.quakes)
        }
        return .unreachable
    }

    /// One timeline date per minute from `start` up to the next refresh, so "how long ago" stays current.
    static func tickDates(from start: Date) -> [Date] {
        stride(from: 0, to: refreshInterval, by: tickInterval).map { start.addingTimeInterval($0) }
    }

    /// "Quakes M4.0+", or "All quakes" when the magnitude is 0.
    static func header(minMagnitude: Double) -> String {
        minMagnitude > 0
            ? String(localized: "Quakes \(QuakeFormat.magnitudeLabel(minMagnitude))+")
            : String(localized: "All quakes")
    }

    /// "No quakes of M4.0+ this week", "No quakes of M2.5+ today", "No quakes today".
    static func emptyText(minMagnitude: Double) -> String {
        guard minMagnitude > 0 else { return String(localized: "No quakes today") }
        let label = QuakeFormat.magnitudeLabel(minMagnitude)
        return coversWeek(minMagnitude: minMagnitude)
            ? String(localized: "No quakes of \(label)+ this week")
            : String(localized: "No quakes of \(label)+ today")
    }

    /// One sentence per quake for VoiceOver: "Magnitude 4.5, Light, 7 km WSW of Manhattan Beach, CA, 12 min ago".
    static func accessibilityText(_ quake: WidgetQuake, now: Date) -> String {
        String(localized: "Magnitude \(QuakeFormat.magnitude(quake.magnitude)), \(quake.band.word), \(quake.place), \(QuakeFormat.ago(quake.date, now: now))")
    }
}
