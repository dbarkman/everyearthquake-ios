import Foundation

/// How far back the Recent feed reaches. Raw values are the API's ISO 8601 `interval` durations.
enum RecentWindow: String, CaseIterable, Identifiable, Sendable {
    case hour = "PT1H"
    case day = "P1D"
    case week = "P7D"
    case month = "P30D"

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

    /// "the last day", for sentences such as "No quakes match these filters in the last day".
    var phrase: String {
        switch self {
        case .hour: String(localized: "the last hour")
        case .day: String(localized: "the last day")
        case .week: String(localized: "the last 7 days")
        case .month: String(localized: "the last 30 days")
        }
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

    /// One page of the feed for these filters.
    func query(window: RecentWindow, start: Int, count: Int) -> QuakeQuery {
        QuakeQuery(
            interval: window.rawValue,
            minMagnitude: minMagnitude > 0 ? minMagnitude : nil,
            type: includeOtherEvents ? nil : "earthquake",
            sort: sort,
            count: count,
            start: start
        )
    }

    /// The single strongest event in the window, so the "Strongest" card is right before every page has loaded.
    func strongestQuery(window: RecentWindow) -> QuakeQuery {
        var query = query(window: window, start: 0, count: 1)
        query.sort = .magnitude
        return query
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
