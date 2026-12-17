import Foundation

/// How far back the Recent feed reaches: the last hour, or today, this week or this month so far in the
/// person's calendar, whose region sets the first day of the week.
enum RecentWindow: String, CaseIterable, Identifiable, Sendable {
    case hour, day, week, month

    var id: String { rawValue }

    /// The chip label: "Hour", "Day", "Week", "Month".
    var chipLabel: String {
        switch self {
        case .hour: String(localized: "Hour")
        case .day: String(localized: "Day")
        case .week: String(localized: "Week")
        case .month: String(localized: "Month")
        }
    }

    /// "Last hour", "Today", "This week", "This month", for VoiceOver on the chip.
    var accessibilityName: String {
        switch self {
        case .hour: String(localized: "Last hour")
        case .day: String(localized: "Today")
        case .week: String(localized: "This week")
        case .month: String(localized: "This month")
        }
    }

    /// "today", for sentences such as "No quakes match these filters today" and "Strongest today".
    var phrase: String {
        switch self {
        case .hour: String(localized: "in the last hour")
        case .day: String(localized: "today")
        case .week: String(localized: "this week")
        case .month: String(localized: "this month")
        }
    }

    /// The heading over the band counts: "Today so far".
    var countsTitle: String {
        switch self {
        case .hour: String(localized: "In the last hour")
        case .day: String(localized: "Today so far")
        case .week: String(localized: "This week so far")
        case .month: String(localized: "This month so far")
        }
    }

    /// The span from the window's start to `now`.
    func range(now: Date, calendar: Calendar = .current) -> RecentRange {
        let start: Date
        switch self {
        case .hour: start = now.addingTimeInterval(-3600)
        case .day: start = calendar.startOfDay(for: now)
        case .week: start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        case .month: start = calendar.dateInterval(of: .month, for: now)?.start ?? calendar.startOfDay(for: now)
        }
        return RecentRange(start: start, end: now)
    }
}

/// The span one load of the feed covers. It stays fixed while the feed pages, so every page reads the same events.
struct RecentRange: Equatable, Hashable, Sendable {
    let start: Date
    let end: Date

    /// UTC ISO 8601 with seconds, e.g. "2026-12-16T07:00:00Z".
    static func apiString(_ date: Date) -> String {
        date.ISO8601Format()
    }
}

/// The Recent feed's saved filters. Persisted as JSON; every key decodes with a default so a save from an
/// older or newer build always loads.
struct RecentFilters: Codable, Equatable, Hashable, Sendable {
    /// 0 means every magnitude.
    var minMagnitude: Double = 0
    var sort: QuakeSort = .time
    /// Quarry blasts, explosions and other events USGS records that aren't earthquakes.
    var includeOtherEvents = false

    /// All, then 1.0 through 7.0.
    static let magnitudeChoices: [Double] = [0, 1, 2, 3, 4, 5, 6, 7]

    /// "All", or "3.0 and up · Minor".
    static func magnitudeChoiceLabel(_ magnitude: Double) -> String {
        guard magnitude > 0 else { return String(localized: "All") }
        return String(localized: "\(QuakeFormat.magnitude(magnitude)) and up · \(Band(magnitude: magnitude).word)")
    }

    static let defaultsKey = "recent.filters.v13"

    init(minMagnitude: Double = 0, sort: QuakeSort = .time, includeOtherEvents: Bool = false) {
        self.minMagnitude = minMagnitude
        self.sort = sort
        self.includeOtherEvents = includeOtherEvents
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = RecentFilters()
        minMagnitude = (try? c.decodeIfPresent(Double.self, forKey: .minMagnitude)) ?? defaults.minMagnitude
        sort = (try? c.decodeIfPresent(QuakeSort.self, forKey: .sort)) ?? defaults.sort
        includeOtherEvents = (try? c.decodeIfPresent(Bool.self, forKey: .includeOtherEvents)) ?? defaults.includeOtherEvents
    }

    var isDefault: Bool { self == RecentFilters() }

    /// "M2.0+ · Strongest first", or nil when every filter is at its default.
    var summary: String? {
        var parts: [String] = []
        if minMagnitude > 0 { parts.append("\(QuakeFormat.magnitudeLabel(minMagnitude))+") }
        switch sort {
        case .time: break
        case .magnitude: parts.append(String(localized: "Strongest first"))
        case .felt: parts.append(String(localized: "Most felt first"))
        case .significance: parts.append(String(localized: "Most significant first"))
        }
        if includeOtherEvents { parts.append(String(localized: "Other events included")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// One page of the feed for these filters, limited to `band` when one is chosen.
    func query(range: RecentRange, band: Band? = nil, start: Int, count: Int) -> QuakeQuery {
        var low = minMagnitude
        var high: Double?
        if let band {
            low = max(low, band.lowerBound)
            high = band.upperBound
        }
        return QuakeQuery(
            interval: nil,
            startDate: RecentRange.apiString(range.start),
            endDate: RecentRange.apiString(range.end),
            minMagnitude: low > 0 ? low : nil,
            maxMagnitude: high,
            type: includeOtherEvents ? nil : "earthquake",
            sort: sort,
            count: count,
            start: start
        )
    }

    /// The single strongest event in the range, so the "Strongest" card is right before every page has loaded.
    func strongestQuery(range: RecentRange, band: Band? = nil) -> QuakeQuery {
        var query = query(range: range, band: band, start: 0, count: 1)
        query.sort = .magnitude
        return query
    }

    /// Whether `band` can hold any quake these filters let through.
    func allows(_ band: Band) -> Bool {
        band.upperBound.map { $0 > minMagnitude } ?? true
    }

    static func load(from defaults: UserDefaults) -> RecentFilters {
        guard let data = defaults.data(forKey: defaultsKey),
              let saved = try? JSONDecoder().decode(RecentFilters.self, from: data) else { return RecentFilters() }
        return saved
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
