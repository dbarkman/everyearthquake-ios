import Foundation

/// The text and decisions behind a quake's Detail screen. Pure, so tests pin them; the views only lay them out.
struct DetailFacts {
    let quake: Quake

    /// A place the distance is measured from: the alert place (named) or the device's last fix (unnamed).
    struct Origin: Equatable {
        var name: String?
        var latitude: Double
        var longitude: Double
    }

    /// One labeled value in the fact grid.
    struct Fact: Identifiable, Equatable {
        let label: String
        let value: String
        var note: String?

        var id: String { label }
    }

    /// One of the three Detail clocks.
    struct Clock: Identifiable, Equatable {
        let label: String
        let time: String
        let offset: String
        /// True when the zone is estimated from the longitude.
        let isApproximate: Bool

        var id: String { label }

        /// "≈UTC+8" when estimated, "UTC−7" otherwise.
        var offsetText: String { (isApproximate ? "≈" : "") + offset }

        var accessibilityText: String {
            let zone = isApproximate ? String(localized: "approximately \(offset)") : offset
            return "\(label), \(time), \(zone)"
        }
    }

    // MARK: Severity

    /// How many of the six ladder ticks are filled: one per band up to and including this quake's band.
    static func ladderFillCount(for band: Band) -> Int { band.rawValue + 1 }

    /// "Light · 4 to 4.9".
    static func bandLine(_ band: Band) -> String { "\(band.word) · \(band.rangeText)" }

    /// "M5.4 Moderate", the navigation title.
    var navigationTitle: String { "\(QuakeFormat.magnitudeLabel(quake.magnitude)) \(quake.band.word)" }

    // MARK: Place

    /// The line under the title: the BigDataCloud place, else USGS's place. Nil when it would only repeat the title.
    var placeLine: String? {
        guard let line = quake.bdcLine ?? quake.place?.nonEmpty, line != quake.displayPlace else { return nil }
        return line
    }

    /// USGS's place when BigDataCloud puts the quake in a different state or country than USGS's text names,
    /// shown as "USGS lists it as …". Nil when they agree or there is nothing to compare.
    var placeHint: String? {
        guard quake.bdcLine != nil, placeLine != nil else { return nil }
        return Self.placeHint(usgsPlace: quake.place, subnational: quake.subnational, country: quake.country)
    }

    static func placeHint(usgsPlace: String?, subnational: String?, country: String?) -> String? {
        guard let place = usgsPlace?.nonEmpty else { return nil }
        let subnational = subnational?.nonEmpty
        let country = country?.nonEmpty
        guard subnational != nil || country != nil else { return nil }
        return placeAgrees(place, subnational: subnational, country: country) ? nil : place
    }

    /// USGS ends a place with its region ("…, CA", "…, China", "…, B.C., MX"), or names only a region
    /// ("Fiji region"). The BigDataCloud names agree when one of them is that region.
    private static func placeAgrees(_ place: String, subnational: String?, country: String?) -> Bool {
        guard let comma = place.range(of: ",", options: .backwards) else {
            let text = normalized(place)
            return [subnational, country].compactMap { $0 }.contains { text.contains(normalized($0)) }
        }
        let region = String(place[comma.upperBound...]).trimmingCharacters(in: .whitespaces)
        if let state = usStateName(region) {
            if let subnational { return normalized(subnational) == normalized(state) }
            return country.map(isUnitedStates) ?? true
        }
        let named = usgsCountryCodes[region.uppercased()] ?? region
        if let subnational, normalized(subnational) == normalized(named) { return true }
        return country.map { sameCountry($0, named) } ?? false
    }

    /// Equal ignoring case and accents, a known renaming ("Turkey", "Türkiye"), or one a prefix of the other
    /// ("Russia", "Russian Federation"). Only countries match by prefix: a province such as Indonesia's
    /// "Papua" must not match USGS's "Papua New Guinea".
    private static func sameCountry(_ bdc: String, _ usgs: String) -> Bool {
        let a = normalized(bdc), b = normalized(usgs)
        if a == b || countryAliases[b]?.contains(a) == true { return true }
        guard min(a.count, b.count) >= 4 else { return false }
        return a.hasPrefix(b) || b.hasPrefix(a)
    }

    /// USGS country names (normalized) whose ISO name, as BigDataCloud sends it, is neither equal nor a prefix.
    private static let countryAliases: [String: Set<String>] = [
        "turkey": ["turkiye"],
        "vietnam": ["viet nam"],
        "laos": ["lao people's democratic republic", "lao people’s democratic republic"],
        "south korea": ["korea (the republic of)", "korea (republic of)", "republic of korea"],
        "cape verde": ["cabo verde"],
        "east timor": ["timor-leste"],
        "timor leste": ["timor-leste"],
    ]

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func isUnitedStates(_ country: String) -> Bool {
        ["united states of america", "united states", "usa"].contains(normalized(country))
    }

    /// The full state name for a USGS state code ("CA") or name ("Alaska"), else nil.
    private static func usStateName(_ region: String) -> String? {
        if let name = usStates[region.uppercased()] { return name }
        return usStates.values.first { normalized($0) == normalized(region) }
    }

    /// Country codes USGS uses at the end of a place ("…, B.C., MX").
    private static let usgsCountryCodes = ["MX": "Mexico"]

    private static let usStates: [String: String] = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California",
        "CO": "Colorado", "CT": "Connecticut", "DE": "Delaware", "DC": "District of Columbia", "FL": "Florida",
        "GA": "Georgia", "HI": "Hawaii", "ID": "Idaho", "IL": "Illinois", "IN": "Indiana", "IA": "Iowa",
        "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana", "ME": "Maine", "MD": "Maryland",
        "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota", "MS": "Mississippi", "MO": "Missouri",
        "MT": "Montana", "NE": "Nebraska", "NV": "Nevada", "NH": "New Hampshire", "NJ": "New Jersey",
        "NM": "New Mexico", "NY": "New York", "NC": "North Carolina", "ND": "North Dakota", "OH": "Ohio",
        "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island", "SC": "South Carolina",
        "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont",
        "VA": "Virginia", "WA": "Washington", "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming",
    ]

    // MARK: Distance

    /// "1,234 mi from Phoenix, AZ", or "12 km from you" for an unnamed origin.
    func distanceText(from origin: Origin, unit: DistanceUnit, locale: Locale = .current) -> String {
        let km = QuakeFormat.kilometersBetween(lat1: origin.latitude, lon1: origin.longitude,
                                               lat2: quake.latitude, lon2: quake.longitude)
        let distance = QuakeFormat.distance(km: km, unit: unit, locale: locale)
        if let name = origin.name?.nonEmpty { return String(localized: "\(distance) from \(name)") }
        return String(localized: "\(distance) from you")
    }

    // MARK: Time

    /// At the epicenter, the person's own zone, and UTC.
    func clocks(deviceZone: TimeZone = .current, locale: Locale = .current) -> [Clock] {
        let date = quake.date
        let epicenter = quake.epicenterTimeZone
        return [
            Clock(label: String(localized: "At the epicenter"),
                  time: QuakeFormat.fullTime(date, zone: epicenter, locale: locale),
                  offset: QuakeFormat.utcOffset(epicenter, at: date),
                  isApproximate: quake.isApproximateTimeZone),
            Clock(label: String(localized: "Your time"),
                  time: QuakeFormat.fullTime(date, zone: deviceZone, locale: locale),
                  offset: QuakeFormat.utcOffset(deviceZone, at: date),
                  isApproximate: false),
            Clock(label: String(localized: "UTC"),
                  time: QuakeFormat.fullTime(date, zone: .gmt, locale: locale),
                  offset: QuakeFormat.utcOffset(.gmt, at: date),
                  isApproximate: false),
        ]
    }

    /// "Updated by USGS 2 hr. ago", or nil when USGS sent no revision time.
    func updatedText(now: Date = .now, locale: Locale = .current) -> String? {
        guard let updated = quake.updated else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(updated) / 1000)
        return String(localized: "Updated by USGS \(QuakeFormat.ago(date, now: now, locale: locale))")
    }

    // MARK: Facts

    /// "Reviewed by a seismologist" / "Automatic", or nil when USGS sent no status.
    var statusText: String? {
        guard let status = quake.status?.nonEmpty else { return nil }
        switch status.lowercased() {
        case "reviewed": return String(localized: "Reviewed by a seismologist")
        case "automatic": return String(localized: "Automatic")
        default: return status.capitalized
        }
    }

    /// The contributing networks as USGS codes, "EW", "CI", "US".
    var networkCodes: [String] {
        let codes = (quake.sources ?? "").split(separator: ",").map { $0.uppercased() }
        if !codes.isEmpty { return codes }
        return quake.net?.nonEmpty.map { [$0.uppercased()] } ?? []
    }

    /// "1 network" / "4 networks".
    var networksText: String {
        let count = quake.sourceCount
        return count == 1 ? String(localized: "1 network") : String(localized: "\(count) networks")
    }

    /// "Also reported by AK (ak0123)" for a network report folded into this quake.
    static func duplicateLine(_ duplicate: Quake) -> String {
        guard let net = duplicate.net?.nonEmpty else { return String(localized: "Also reported as \(duplicate.id)") }
        return String(localized: "Also reported by \(net.uppercased()) (\(duplicate.id))")
    }

    /// The two-column grid: depth, status, significance, networks and event id (each only when USGS sent it).
    func facts(unit: DistanceUnit, locale: Locale = .current) -> [Fact] {
        var facts: [Fact] = []
        if let depth = QuakeFormat.depth(quake.depth, unit: unit, locale: locale) {
            facts.append(Fact(label: String(localized: "Depth"), value: depth))
        }
        if let statusText {
            facts.append(Fact(label: String(localized: "Status"), value: statusText))
        }
        if let sig = quake.sig {
            facts.append(Fact(label: String(localized: "Significance"),
                              value: sig.formatted(.number.locale(locale)),
                              note: String(localized: "USGS scale, 0 to 1,000 and up")))
        }
        let codes = networkCodes
        facts.append(Fact(label: String(localized: "Networks"), value: networksText,
                          note: codes.isEmpty ? nil : codes.joined(separator: ", ")))
        facts.append(Fact(label: String(localized: "Event ID"), value: quake.id))
        return facts
    }

    // MARK: PAGER level

    /// USGS's PAGER alert level for this quake, or nil when USGS has not issued one (most quakes).
    var pagerAlert: PagerAlert? { PagerAlert(usgsValue: quake.alert) }

    // MARK: Felt reports

    /// "1 report" / "29,146 reports".
    static func feltText(_ count: Int, locale: Locale = .current) -> String {
        count == 1 ? String(localized: "1 report") : String(localized: "\(count.formatted(.number.locale(locale))) reports")
    }

    /// True when USGS has a measured intensity worth showing (MMI I or more).
    var showsMeasuredIntensity: Bool { (quake.mmi ?? 0) >= 1 && QuakeFormat.roman(quake.mmi) != nil }

    // MARK: Sharing

    /// "M5.4 earthquake, 73 km ENE of Dingxi, China".
    var shareText: String {
        "\(QuakeFormat.magnitudeLabel(quake.magnitude)) \(quake.type.lowercased()), \(quake.displayPlace)"
    }

    var coordinatesText: String {
        QuakeFormat.coordinates(latitude: quake.latitude, longitude: quake.longitude)
    }

    static let tsunamiURL = URL(string: "https://www.tsunami.gov")!
}

/// A USGS PAGER level: USGS's estimate of the shaking's impact on people and property. USGS reports the higher of
/// two levels, one for fatalities and one for economic losses, so each meaning names damage or casualties, never
/// both at once. It is an impact estimate published after the quake, not a warning.
enum PagerAlert: String, CaseIterable, Sendable {
    case green, yellow, orange, red

    /// Reads USGS's `alert` value ("green", "Yellow"); nil for none or anything unknown.
    init?(usgsValue: String?) {
        guard let value = usgsValue?.nonEmpty?.lowercased() else { return nil }
        self.init(rawValue: value)
    }

    /// "Green", "Yellow", "Orange", "Red".
    var word: String {
        switch self {
        case .green: String(localized: "Green")
        case .yellow: String(localized: "Yellow")
        case .orange: String(localized: "Orange")
        case .red: String(localized: "Red")
        }
    }

    /// What USGS's estimate says for this level.
    var meaning: String {
        switch self {
        case .green: String(localized: "USGS estimates little or no impact from the shaking.")
        case .yellow: String(localized: "USGS estimates some damage or casualties are possible.")
        case .orange: String(localized: "USGS estimates significant damage or casualties are likely.")
        case .red: String(localized: "USGS estimates extensive damage or casualties are probable.")
        }
    }

    /// What PAGER is, shown under every level.
    static let about = String(localized: "PAGER is USGS's estimate of the shaking's impact, published after the quake. It is not a warning.")

    /// "USGS PAGER level, Orange. USGS estimates …", for VoiceOver.
    var accessibilityText: String {
        String(localized: "USGS PAGER level, \(word). \(meaning) \(Self.about)")
    }
}
