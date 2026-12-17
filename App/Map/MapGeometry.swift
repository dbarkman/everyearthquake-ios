import Foundation
import MapKit

/// The Map tab's two time windows. Week drops quakes under M2.5 so a week of markers stays readable.
enum MapWindow: String, CaseIterable, Identifiable, Sendable {
    case day, week

    var id: String { rawValue }

    static let weekMinimumMagnitude = 2.5

    var title: String {
        switch self {
        case .day: String(localized: "Day")
        case .week: String(localized: "Week")
        }
    }

    /// The legend's description of what is plotted: "Past day, all magnitudes" / "Past week, M2.5+".
    var legendNote: String {
        switch self {
        case .day: String(localized: "Past day, all magnitudes")
        case .week: String(localized: "Past week, \(QuakeFormat.magnitudeLabel(Self.weekMinimumMagnitude))+")
        }
    }

    /// The first page of this window's query, newest first.
    var query: QuakeQuery {
        switch self {
        case .day: QuakeQuery(interval: "P1D", count: MapGeometry.pageSize)
        case .week: QuakeQuery(interval: "P7D", minMagnitude: Self.weekMinimumMagnitude, count: MapGeometry.pageSize)
        }
    }
}

/// Pure geometry and ordering for the Map tab, kept out of the views so tests pin it.
struct MapGeometry {
    /// The API's largest page.
    static let pageSize = 1000
    /// How much bigger each whole magnitude draws, and the cap relative to the base size.
    static let growthPerMagnitude = 1.35
    static let maxScale = 6.0
    /// Loaded data older than this reloads when the tab or the app comes back.
    static let maxAge: TimeInterval = 60

    /// Marker diameter: `base` at M1 and below, growing exponentially per magnitude, capped at `maxScale × base`
    /// (M7 and up), and never smaller than `minimum`.
    static func markerDiameter(magnitude: Double?, base: CGFloat, minimum: CGFloat = 0) -> CGFloat {
        let clamped = min(max(magnitude ?? 0, 1), 8)
        let scale = min(pow(growthPerMagnitude, clamped - 1), maxScale)
        return max(base * scale, minimum)
    }

    /// Drawing order: smallest first so larger quakes draw on top; at equal magnitude the newest draws last.
    static func drawingOrder(_ entries: [MergedQuake]) -> [MergedQuake] {
        entries.sorted { a, b in
            let ma = a.primary.magnitude ?? -.infinity
            let mb = b.primary.magnitude ?? -.infinity
            if ma != mb { return ma < mb }
            if a.primary.time != b.primary.time { return a.primary.time < b.primary.time }
            return a.id < b.id
        }
    }

    /// True when the plotted data should reload: nothing loaded, a different window, or older than `maxAge`.
    static func needsReload(loadedAt: Date?, loadedWindow: MapWindow?, window: MapWindow, now: Date) -> Bool {
        guard let loadedAt, loadedWindow == window else { return true }
        return now.timeIntervalSince(loadedAt) > maxAge
    }

    /// The whole world, centered on the Atlantic.
    static let world = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 20, longitude: 0),
        span: MKCoordinateSpan(latitudeDelta: 140, longitudeDelta: 360)
    )

    /// The smallest region holding every coordinate, padded. Longitudes take the shortest arc, so quakes on both
    /// sides of the antimeridian (Fiji, the Aleutians) fit in a narrow region centered on 180° rather than one
    /// spanning the globe. Falls back to the world when there is nothing to fit.
    static func fittingRegion(
        for coordinates: [CLLocationCoordinate2D], padding: Double = 1.3, minimumSpan: Double = 4
    ) -> MKCoordinateRegion {
        guard !coordinates.isEmpty else { return world }
        let latitudes = coordinates.map(\.latitude)
        let minLat = latitudes.min()!, maxLat = latitudes.max()!
        let arc = longitudeArc(coordinates.map(\.longitude))
        let latDelta = min(max((maxLat - minLat) * padding, minimumSpan), 170)
        let lonDelta = min(max(arc.span * padding, minimumSpan), 360)
        let centerLat = min(max((minLat + maxLat) / 2, -80), 80)
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: centerLat, longitude: arc.center),
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }

    /// The shortest arc of longitude covering every value: its center (in -180..<180) and width in degrees.
    /// Found by leaving out the widest empty gap between neighboring longitudes, wrapping around 180°.
    static func longitudeArc(_ longitudes: [Double]) -> (center: Double, span: Double) {
        let sorted = longitudes.map(normalizedLongitude).sorted()
        guard let first = sorted.first, let last = sorted.last else { return (0, 360) }
        var widestGap = first + 360 - last
        var arcStart = first
        for (a, b) in zip(sorted, sorted.dropFirst()) where b - a > widestGap {
            widestGap = b - a
            arcStart = b
        }
        let span = 360 - widestGap
        return (normalizedLongitude(arcStart + span / 2), span)
    }

    /// A longitude in -180..<180.
    static func normalizedLongitude(_ value: Double) -> Double {
        let shifted = (value + 180).truncatingRemainder(dividingBy: 360)
        return (shifted < 0 ? shifted + 360 : shifted) - 180
    }
}

/// Text the map speaks and shows for one quake. Pure, so tests pin it.
struct MapText {
    /// The VoiceOver label of a marker: "Magnitude 4.2, Light, 12 km N of X, 3 hr. ago".
    static func markerLabel(_ quake: Quake, now: Date = .now, locale: Locale = .current) -> String {
        var parts = [
            String(localized: "Magnitude \(QuakeFormat.magnitude(quake.magnitude, locale: locale))"),
            quake.band.word,
            quake.displayPlace,
            QuakeFormat.ago(quake.date, now: now, locale: locale),
        ]
        if quake.type != "earthquake" { parts.append(quake.type.capitalized) }
        return parts.joined(separator: ", ")
    }

    /// One of the selection sheet's three clocks.
    struct Clock: Equatable, Identifiable {
        let title: String
        let time: String
        var id: String { title }
    }

    /// The epicenter's local time (with "≈" before an estimated offset), the person's own time, and UTC.
    static func clocks(for quake: Quake, userZone: TimeZone = .current, locale: Locale = .current) -> [Clock] {
        let date = quake.date
        let epicenter = quake.epicenterTimeZone
        let approx = quake.isApproximateTimeZone ? "≈" : ""
        return [
            Clock(
                title: String(localized: "At the epicenter"),
                time: "\(QuakeFormat.fullTime(date, zone: epicenter, locale: locale)) · \(approx)\(QuakeFormat.utcOffset(epicenter, at: date))"
            ),
            Clock(
                title: String(localized: "Your time"),
                time: "\(QuakeFormat.fullTime(date, zone: userZone, locale: locale)) · \(QuakeFormat.utcOffset(userZone, at: date))"
            ),
            Clock(title: String(localized: "UTC"), time: QuakeFormat.fullTime(date, zone: .gmt, locale: locale)),
        ]
    }
}
