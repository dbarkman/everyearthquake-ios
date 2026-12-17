import Foundation

/// How far back a place search looks.
enum SearchWindow: String, CaseIterable, Identifiable, Sendable {
    case week, month, year

    var id: String { rawValue }

    /// The API's ISO 8601 `interval`.
    var interval: String {
        switch self {
        case .week: "P7D"
        case .month: "P30D"
        case .year: "P365D"
        }
    }

    /// Chip title: "Week", "Month", "Year".
    var title: String {
        switch self {
        case .week: String(localized: "Week")
        case .month: String(localized: "Month")
        case .year: String(localized: "Year")
        }
    }

    /// "in the last week".
    var phrase: String {
        switch self {
        case .week: String(localized: "in the last week")
        case .month: String(localized: "in the last month")
        case .year: String(localized: "in the last year")
        }
    }
}

/// One place search: where, how far, how long and how strong. Changing any part starts a new search.
struct SearchRequest: Equatable, Sendable {
    /// The API returns at most 100 records per radius query; a shorter page is the last one.
    static let pageSize = 100
    static let radiusChoices: [Double] = [50, 100, 250, 500]
    static let magnitudeChoices: [Double] = [0, 2.5, 4, 5]

    var place: AlertPlace
    var radius: Double = 100
    var window: SearchWindow = .month
    /// 0 means every magnitude.
    var minMagnitude: Double = 0
    var units: DistanceUnit = .miles

    /// The page starting at `start`, newest first.
    func query(start: Int) -> QuakeQuery {
        QuakeQuery(
            interval: window.interval,
            minMagnitude: minMagnitude > 0 ? minMagnitude : nil,
            sort: .time,
            count: Self.pageSize,
            start: start,
            latitude: place.latitude,
            longitude: place.longitude,
            radius: radius,
            units: units
        )
    }

    /// "100 mi".
    static func radiusText(_ radius: Double, units: DistanceUnit, locale: Locale = .current) -> String {
        "\(radius.formatted(.number.precision(.fractionLength(0)).locale(locale))) \(units.shortName)"
    }

    /// "All magnitudes", "M2.5+", "M4.0+".
    static func magnitudeTitle(_ value: Double, locale: Locale = .current) -> String {
        value > 0 ? "\(QuakeFormat.magnitudeLabel(value, locale: locale))+" : String(localized: "All magnitudes")
    }

    /// "within 100 mi in the last month", or "of M2.5 or stronger within 100 mi in the last month".
    func scope(locale: Locale = .current) -> String {
        let distance = Self.radiusText(radius, units: units, locale: locale)
        let base = String(localized: "within \(distance) \(window.phrase)")
        guard minMagnitude > 0 else { return base }
        return String(localized: "of M\(QuakeFormat.magnitude(minMagnitude, locale: locale)) or stronger \(base)")
    }

    /// The results header: "23 quakes within 100 mi in the last month", "100+ quakes …" while more pages remain.
    func summary(count: Int, hasMore: Bool, locale: Locale = .current) -> String {
        let number = count.formatted(.number.locale(locale))
        let scope = scope(locale: locale)
        if hasMore { return String(localized: "\(number)+ quakes \(scope)") }
        return count == 1 ? String(localized: "1 quake \(scope)") : String(localized: "\(number) quakes \(scope)")
    }

    /// The empty state: "USGS recorded no quakes within 50 mi in the last week."
    func emptyText(locale: Locale = .current) -> String {
        String(localized: "USGS recorded no quakes \(scope(locale: locale)). Try a wider radius or a longer window.")
    }
}

/// The pages fetched so far for one request. Offset paging can repeat a record when new quakes arrive between
/// pages, so records already held are skipped.
struct SearchResults: Equatable, Sendable {
    private(set) var quakes: [Quake] = []
    /// The `start` of the next page.
    private(set) var nextStart = 0
    private(set) var hasMore = false

    mutating func append(page: [Quake]) {
        let known = Set(quakes.map(\.id))
        quakes += page.filter { !known.contains($0.id) }
        nextStart += page.count
        hasMore = page.count >= SearchRequest.pageSize
    }

    /// Network reports of one quake folded together, newest first. Runs off the main actor: a year of a busy
    /// region is thousands of records.
    @concurrent
    static func merged(_ quakes: [Quake]) async -> [MergedQuake] {
        DuplicateMerger.merge(quakes)
    }
}

/// The last few places searched, newest first, kept in UserDefaults.
struct RecentSearches {
    static let limit = 5
    /// Two places this close (or with the same name) are the same search.
    static let sameKilometers = 1.0

    let defaults: UserDefaults
    let key: String

    init(defaults: UserDefaults = .standard, key: String = "search.recentPlaces") {
        self.defaults = defaults
        self.key = key
    }

    func load() -> [AlertPlace] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([AlertPlace].self, from: data)) ?? []
    }

    /// Saves `place` as the newest search and returns the new list.
    @discardableResult
    func add(_ place: AlertPlace) -> [AlertPlace] {
        let list = Self.adding(place, to: load())
        save(list)
        return list
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }

    /// `place` first, without any earlier copy of it, at most `limit` long.
    static func adding(_ place: AlertPlace, to list: [AlertPlace]) -> [AlertPlace] {
        let others = list.filter { !isSame($0, place) }
        return Array(([place] + others).prefix(limit))
    }

    static func isSame(_ a: AlertPlace, _ b: AlertPlace) -> Bool {
        if a.name.localizedCaseInsensitiveCompare(b.name) == .orderedSame { return true }
        let km = QuakeFormat.kilometersBetween(lat1: a.latitude, lon1: a.longitude, lat2: b.latitude, lon2: b.longitude)
        return km <= sameKilometers
    }

    private func save(_ list: [AlertPlace]) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: key)
        }
    }
}
