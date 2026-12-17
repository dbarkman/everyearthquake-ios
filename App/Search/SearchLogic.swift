import Foundation

/// Where a search is measured from: one place with a radius, or the whole world.
enum SearchOrigin: Equatable, Sendable {
    /// A place found by the search field, the current location, the alert place or typed coordinates.
    case place(AlertPlace)
    /// Worldwide, with no radius.
    case anywhere

    var place: AlertPlace? {
        if case .place(let place) = self { return place }
        return nil
    }

    var isAnywhere: Bool { self == .anywhere }

    /// The results title: the place's name, or "Worldwide".
    var title: String { place?.name ?? String(localized: "Worldwide") }
}

/// A calendar day as the date pickers and quake dates show it, without a time or zone. The app's Gregorian
/// calendar is Foundation's, which counts Julian days before 15 October 1582.
struct SearchDay: Hashable, Comparable, Sendable {
    var year: Int
    var month: Int
    var day: Int

    /// The day `date` falls on in `calendar`'s zone.
    init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    static func < (a: SearchDay, b: SearchDay) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    /// This day at the given wall-clock time in `calendar`'s zone.
    func date(hour: Int = 0, minute: Int = 0, second: Int = 0, calendar: Calendar) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        return calendar.date(from: parts) ?? .distantPast
    }

    /// The first moment of this day in `calendar`'s zone. Read from noon, so a day whose midnight is skipped by a
    /// daylight-time change starts when its first hour does.
    func start(calendar: Calendar) -> Date {
        calendar.startOfDay(for: date(hour: 12, calendar: calendar))
    }

    /// The first moment of the next day in `calendar`'s zone, so a day with a repeated hour keeps both.
    func end(calendar: Calendar) -> Date {
        let next = calendar.date(byAdding: .day, value: 1, to: date(hour: 12, calendar: calendar)) ?? .distantFuture
        return calendar.startOfDay(for: next)
    }
}

/// The API's date-time text for an instant: UTC, with the date in the proleptic Gregorian calendar the server
/// reads, "1906-04-18T13:12:00+00:00". Before 15 October 1582 those digits differ from the Julian day the app shows
/// for the same instant, so they are worked out here rather than taken from a `Calendar`.
enum APIDateTime {
    static func string(_ date: Date) -> String {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down))
        let days = Int((Double(seconds) / 86_400).rounded(.down))
        let secondOfDay = seconds - days * 86_400
        let (year, month, day) = civil(daysSince1970: days)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d+00:00", year, month, day,
                      secondOfDay / 3600, secondOfDay % 3600 / 60, secondOfDay % 60)
    }

    /// The proleptic Gregorian year, month and day of a count of days since 1970-01-01 (Howard Hinnant's
    /// `civil_from_days`).
    static func civil(daysSince1970 days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month, day)
    }
}

/// A custom span of whole days, From through To, in the person's time zone.
struct SearchDateRange: Hashable, Sendable {
    /// The first day the picker offers. It sits far below the oldest USGS record, so an older record USGS adds
    /// is still reachable. Year 1 is out: its Julian January 1 falls in year 0 of the proleptic Gregorian calendar
    /// the server reads, and the server has no year 0.
    static let earliest = SearchDay(year: 1000, month: 1, day: 1)

    private(set) var from: SearchDay
    private(set) var to: SearchDay

    /// Puts the days in order and keeps them between `earliest` and `today`.
    init(from: SearchDay, to: SearchDay, today: SearchDay) {
        let low = min(max(min(from, to), Self.earliest), today)
        let high = min(max(max(from, to), Self.earliest), today)
        self.from = low
        self.to = high
    }

    /// The range for two picked dates, read in `calendar`'s zone.
    init(from: Date, to: Date, now: Date = .now, calendar: Calendar) {
        self.init(from: SearchDay(from, calendar: calendar), to: SearchDay(to, calendar: calendar),
                  today: SearchDay(now, calendar: calendar))
    }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = QuakeFormat.gregorian
        calendar.timeZone = zone
        return calendar
    }

    /// The `startDate` to send: the first moment of the From day in `zone`.
    func startDate(zone: TimeZone) -> String {
        APIDateTime.string(from.start(calendar: Self.calendar(zone)))
    }

    /// The `endDate` to send: the last second of the To day in `zone`.
    func endDate(zone: TimeZone) -> String {
        APIDateTime.string(to.end(calendar: Self.calendar(zone)).addingTimeInterval(-1))
    }

    var isSingleDay: Bool { from == to }

    /// "Apr 1 – 30, 1906", or "Apr 18, 1906" for one day.
    func text(locale: Locale = .current, zone: TimeZone = .current) -> String {
        let calendar = Self.calendar(zone)
        let start = from.date(hour: 12, calendar: calendar)
        let end = to.date(hour: 12, calendar: calendar)
        var style = Date.IntervalFormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: zone)
        style.timeZone = zone
        return (start..<end).formatted(style)
    }

    /// The last `days` days, ending today.
    static func last(days: Int, now: Date = .now, calendar: Calendar) -> SearchDateRange {
        let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now
        return SearchDateRange(from: start, to: now, now: now, calendar: calendar)
    }
}

/// How far back a search looks.
enum SearchWindow: Hashable, Sendable {
    case week, month, year
    /// No time filter: every event USGS holds, however old.
    case allTime
    case custom(SearchDateRange)

    /// The chips, in order. Custom has its own chip.
    static let presets: [SearchWindow] = [.week, .month, .year, .allTime]

    /// The API's ISO 8601 `interval`; nil for all time and for custom dates.
    var interval: String? {
        switch self {
        case .week: "P7D"
        case .month: "P30D"
        case .year: "P365D"
        case .allTime, .custom: nil
        }
    }

    var customRange: SearchDateRange? {
        if case .custom(let range) = self { return range }
        return nil
    }

    /// The days the Custom sheet opens on: the chosen days, or the span the active preset covers. All Time has no
    /// span of its own, so it opens on the last 30 days.
    func dateSheetRange(now: Date = .now, calendar: Calendar) -> SearchDateRange {
        switch self {
        case .custom(let range): range
        case .week: .last(days: 7, now: now, calendar: calendar)
        case .month, .allTime: .last(days: 30, now: now, calendar: calendar)
        case .year: .last(days: 365, now: now, calendar: calendar)
        }
    }

    /// Chip title: "Week", "Month", "Year", "All Time", or the custom span.
    func title(locale: Locale = .current, zone: TimeZone = .current) -> String {
        switch self {
        case .week: String(localized: "Week")
        case .month: String(localized: "Month")
        case .year: String(localized: "Year")
        case .allTime: String(localized: "All Time")
        case .custom(let range): range.text(locale: locale, zone: zone)
        }
    }

    /// For VoiceOver on the chip: "Last week", "All time", "From Apr 1 – 30, 1906".
    func accessibilityName(locale: Locale = .current, zone: TimeZone = .current) -> String {
        switch self {
        case .week: String(localized: "Last week")
        case .month: String(localized: "Last month")
        case .year: String(localized: "Last year")
        case .allTime: String(localized: "All time")
        case .custom: phrase(locale: locale, zone: zone).capitalizedFirst
        }
    }

    /// "in the last week", "since records began", "from Apr 1 – 30, 1906", "on Apr 18, 1906".
    func phrase(locale: Locale = .current, zone: TimeZone = .current) -> String {
        switch self {
        case .week: String(localized: "in the last week")
        case .month: String(localized: "in the last month")
        case .year: String(localized: "in the last year")
        case .allTime: String(localized: "since records began")
        case .custom(let range):
            range.isSingleDay
                ? String(localized: "on \(range.text(locale: locale, zone: zone))")
                : String(localized: "from \(range.text(locale: locale, zone: zone))")
        }
    }
}

/// Which USGS event types a search returns. Raw values are the API's `type` values.
enum SearchEventType: String, CaseIterable, Identifiable, Sendable {
    case earthquakes = "earthquake"
    /// Earthquakes plus quarry blasts, explosions and the other events USGS records.
    case all
    /// Only the events that aren't earthquakes.
    case others = "notEarthquake"

    var id: String { rawValue }

    /// The menu choice: "Earthquakes", "Earthquakes and other events", "Other events only".
    var title: String {
        switch self {
        case .earthquakes: String(localized: "Earthquakes")
        case .all: String(localized: "Earthquakes and other events")
        case .others: String(localized: "Other events only")
        }
    }

    /// "23 quakes", "1 event", "23 other events".
    func count(_ number: String, isOne: Bool) -> String {
        switch self {
        case .earthquakes: isOne ? String(localized: "1 quake") : String(localized: "\(number) quakes")
        case .all: isOne ? String(localized: "1 event") : String(localized: "\(number) events")
        case .others: isOne ? String(localized: "1 other event") : String(localized: "\(number) other events")
        }
    }

    /// The plural noun on its own: "quakes", "events", "other events".
    var plural: String {
        switch self {
        case .earthquakes: String(localized: "quakes")
        case .all: String(localized: "events")
        case .others: String(localized: "other events")
        }
    }
}

/// One search: where, how far, how long, how strong, which events and in what order. Changing any part starts a
/// new search.
struct SearchRequest: Equatable, Sendable {
    /// One page. The API returns at most 100 records per radius query, so every search pages by 100; a shorter
    /// page is the last one.
    static let pageSize = 100
    /// The API's largest `start`.
    static let maxStart = 100_000
    static let radiusChoices: [Double] = [50, 100, 250, 500]
    /// Every whole level up to M9, plus USGS's own M2.5 feed cutoff, so the largest quakes are one pick away.
    static let magnitudeChoices: [Double] = [0, 1, 2, 2.5, 3, 4, 5, 6, 7, 8, 9]

    var origin: SearchOrigin
    var radius: Double = 100
    var window: SearchWindow = .month
    /// 0 means every magnitude.
    var minMagnitude: Double = 0
    var eventType: SearchEventType = .earthquakes
    var sort: QuakeSort = .time
    var units: DistanceUnit = .miles
    /// The zone custom days start and end in.
    var zone: TimeZone = .current

    /// The page starting at `start`.
    func query(start: Int) -> QuakeQuery {
        let place = origin.place
        return QuakeQuery(
            interval: window.interval,
            startDate: window.customRange?.startDate(zone: zone),
            endDate: window.customRange?.endDate(zone: zone),
            minMagnitude: minMagnitude > 0 ? minMagnitude : nil,
            type: eventType.rawValue,
            sort: sort,
            count: Self.pageSize,
            start: start,
            latitude: place?.latitude,
            longitude: place?.longitude,
            radius: place == nil ? nil : radius,
            units: place == nil ? nil : units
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

    /// "within 100 mi" or "worldwide".
    func whereText(locale: Locale = .current) -> String {
        guard origin.place != nil else { return String(localized: "worldwide") }
        return String(localized: "within \(Self.radiusText(radius, units: units, locale: locale))")
    }

    /// "within 100 mi in the last month", or "of M2.5 or stronger worldwide since records began". Under the
    /// "Worldwide" title the place is already said, so `naming: false` leaves "worldwide" out.
    func scope(naming: Bool = true, locale: Locale = .current) -> String {
        let when = window.phrase(locale: locale, zone: zone)
        let base = naming || origin.place != nil ? "\(whereText(locale: locale)) \(when)" : when
        guard minMagnitude > 0 else { return base }
        return String(localized: "of M\(QuakeFormat.magnitude(minMagnitude, locale: locale)) or stronger \(base)")
    }

    /// The order after a summary, " · Strongest first"; nothing for newest first, the default.
    private var orderSuffix: String {
        sort == .time ? "" : " · \(sort.summaryText)"
    }

    /// The results line under the title: "23 quakes within 100 mi in the last month", "100+ events since records
    /// began · Strongest first" worldwide while more pages remain.
    func summary(count: Int, hasMore: Bool, locale: Locale = .current) -> String {
        let number = count.formatted(.number.locale(locale))
        let counted = hasMore
            ? eventType.count("\(number)+", isOne: false)
            : eventType.count(number, isOne: count == 1)
        return "\(counted) \(scope(naming: false, locale: locale))\(orderSuffix)"
    }

    /// The line while the first page loads: "Quakes within 100 mi in the last month · Oldest first".
    func heading(locale: Locale = .current) -> String {
        "\(eventType.plural.capitalizedFirst) \(scope(naming: false, locale: locale))\(orderSuffix)"
    }

    /// The empty state: what was searched, then only the changes that could find more. "USGS recorded no quakes
    /// within 50 mi in the last week. Try a wider radius, a longer time span, or a lower magnitude."
    func emptyText(locale: Locale = .current) -> String {
        let found = String(localized: "USGS recorded no \(eventType.plural) \(scope(locale: locale)).")
        var tries: [String] = []
        if eventType == .others { tries.append(String(localized: "including earthquakes")) }
        if origin.place != nil, radius < Self.radiusChoices.max() ?? radius {
            tries.append(String(localized: "a wider radius"))
        }
        if window != .allTime { tries.append(String(localized: "a longer time span")) }
        if minMagnitude > 0 { tries.append(String(localized: "a lower magnitude")) }
        guard !tries.isEmpty else { return found }
        let list = tries.formatted(.list(type: .or).locale(locale))
        return "\(found) \(String(localized: "Try \(list)."))"
    }

    /// What the chosen events and order mean, shown under the filters when either needs saying; nil otherwise.
    var filterNote: String? {
        var notes: [String] = []
        if eventType != .earthquakes { notes.append(FilterNotes.otherEvents) }
        if sort == .shaking || sort == .feltIntensity { notes.append(FilterNotes.intensityOrders) }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }
}

/// Explanations Search and Recent share, so both tabs describe their filters in the same words.
enum FilterNotes {
    /// What "other events" are.
    static var otherEvents: String {
        String(localized: "Other events are quarry blasts, explosions and other events USGS records that aren't earthquakes.")
    }

    /// How the two intensity orders differ.
    static var intensityOrders: String {
        String(localized: "Strongest shaking follows USGS's estimate from instruments. Felt intensity follows what people reported to USGS, then how many reported.")
    }
}

/// The pages fetched so far for one request. Offset paging can repeat a record when new quakes arrive between
/// pages, so records already held are skipped.
struct SearchResults: Equatable, Sendable {
    private(set) var quakes: [Quake] = []
    /// The `start` of the next page.
    private(set) var nextStart = 0
    private(set) var hasMore = false
    /// More records match, but the next page would start past the API's largest `start`.
    private(set) var reachedLimit = false

    mutating func append(page: [Quake]) {
        let known = Set(quakes.map(\.id))
        quakes += page.filter { !known.contains($0.id) }
        nextStart += page.count
        let full = page.count >= SearchRequest.pageSize
        hasMore = full && nextStart <= SearchRequest.maxStart
        reachedLimit = full && !hasMore
    }

    /// Network reports of one quake folded together, in the order the API sent them. Runs off the main actor:
    /// a year of a busy region is thousands of records.
    @concurrent
    static func merged(_ quakes: [Quake]) async -> [MergedQuake] {
        DuplicateMerger.merge(quakes)
    }
}

/// The last few places searched, newest first, kept in UserDefaults.
struct RecentSearches {
    static let limit = 5
    /// Two places this close are the same search. Names alone never match: typed coordinates can carry the name of
    /// a city kilometers away.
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
        let km = QuakeFormat.kilometersBetween(lat1: a.latitude, lon1: a.longitude, lat2: b.latitude, lon2: b.longitude)
        return km <= sameKilometers
    }

    private func save(_ list: [AlertPlace]) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: key)
        }
    }
}

private extension String {
    /// "quakes" → "Quakes"; the rest is left alone.
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
