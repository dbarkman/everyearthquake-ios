import Foundation

/// Distance units for display and for alert radii. Raw values match the API's `units` parameter.
enum DistanceUnit: String, Codable, CaseIterable, Sendable, Identifiable {
    case miles, kilometers

    var id: String { rawValue }

    /// Miles where the person's locale measures in US or UK units, kilometers elsewhere.
    static var localeDefault: DistanceUnit {
        Locale.current.measurementSystem == .metric ? .kilometers : .miles
    }

    var shortName: String {
        self == .miles ? String(localized: "mi") : String(localized: "km")
    }

    var longName: String {
        self == .miles ? String(localized: "miles") : String(localized: "kilometers")
    }

    func fromKilometers(_ km: Double) -> Double { self == .miles ? km / 1.609344 : km }
    func toKilometers(_ value: Double) -> Double { self == .miles ? value * 1.609344 : value }
}

/// All display formatting. Every function is pure and takes its zone and locale, so tests pin them.
/// Dates always come from epoch milliseconds and use the Gregorian calendar, whatever the device calendar is.
enum QuakeFormat {
    /// "4.2", one decimal, always ("3.0", never "3"). "–" when USGS has no magnitude yet.
    static func magnitude(_ value: Double?, locale: Locale = .current) -> String {
        guard let value else { return "–" }
        return value.formatted(.number.precision(.fractionLength(1)).locale(locale))
    }

    /// "M4.2".
    static func magnitudeLabel(_ value: Double?, locale: Locale = .current) -> String {
        "M" + magnitude(value, locale: locale)
    }

    /// "UTC−7", "UTC+5:30", "UTC" for a zone at the given instant. Uses a real minus sign.
    static func utcOffset(_ zone: TimeZone, at date: Date) -> String {
        let seconds = zone.secondsFromGMT(for: date)
        if seconds == 0 { return "UTC" }
        let sign = seconds < 0 ? "−" : "+"
        let hours = abs(seconds) / 3600
        let minutes = (abs(seconds) % 3600) / 60
        return minutes == 0 ? "UTC\(sign)\(hours)" : String(format: "UTC%@%d:%02d", sign, hours, minutes)
    }

    /// "3:42 PM" in the given zone.
    static func clock(_ date: Date, zone: TimeZone, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: gregorian, timeZone: zone)
        style.timeZone = zone
        return date.formatted(style)
    }

    /// "Tue" in the given zone.
    static func weekday(_ date: Date, zone: TimeZone, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: gregorian, timeZone: zone).weekday(.abbreviated)
        style.timeZone = zone
        return date.formatted(style)
    }

    /// The row time: "Tue 3:42 PM · UTC−7" at the epicenter, with "≈" before the offset when the zone is
    /// estimated from the longitude.
    static func epicenterTime(_ quake: Quake, locale: Locale = .current) -> String {
        let zone = quake.epicenterTimeZone
        let offset = utcOffset(zone, at: quake.date)
        let approx = quake.isApproximateTimeZone ? "≈" : ""
        return "\(weekday(quake.date, zone: zone, locale: locale)) \(clock(quake.date, zone: zone, locale: locale)) · \(approx)\(offset)"
    }

    /// "Tue, Dec 15, 3:42 PM" in the given zone (Detail clocks).
    static func fullTime(_ date: Date, zone: TimeZone, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, calendar: gregorian, timeZone: zone)
            .weekday(.abbreviated)
        style.timeZone = zone
        return date.formatted(style)
    }

    /// "12 min ago", "3 hr ago", "2 days ago".
    static func ago(_ date: Date, now: Date = .now, locale: Locale = .current) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.calendar = gregorian
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .numeric
        if now.timeIntervalSince(date) < 60 { return String(localized: "just now") }
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// The day key a feed groups by: start of the quake's day in the person's own zone.
    static func dayStart(_ date: Date, zone: TimeZone = .current) -> Date {
        var cal = gregorian
        cal.timeZone = zone
        return cal.startOfDay(for: date)
    }

    /// Feed day header: "Today", "Yesterday", or "Sunday, December 13".
    static func dayHeader(_ day: Date, now: Date = .now, zone: TimeZone = .current, locale: Locale = .current) -> String {
        var cal = gregorian
        cal.timeZone = zone
        if cal.isDate(day, inSameDayAs: now) { return String(localized: "Today") }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(day, inSameDayAs: yesterday) {
            return String(localized: "Yesterday")
        }
        var style = Date.FormatStyle(locale: locale, calendar: cal, timeZone: zone).weekday(.wide).month(.wide).day()
        style.timeZone = zone
        return day.formatted(style)
    }

    /// "10 km deep" / "6 mi deep". USGS depth is kilometers.
    static func depth(_ km: Double?, unit: DistanceUnit, locale: Locale = .current) -> String? {
        guard let km else { return nil }
        let value = unit.fromKilometers(km)
        let number = value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0)).locale(locale))
        return String(localized: "\(number) \(unit.shortName) deep")
    }

    /// "1,234 mi" / "12 km".
    static func distance(km: Double, unit: DistanceUnit, locale: Locale = .current) -> String {
        let value = unit.fromKilometers(km)
        let number = value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0)).locale(locale))
        return "\(number) \(unit.shortName)"
    }

    /// "33.2975° N, 116.7710° W".
    static func coordinates(latitude: Double, longitude: Double) -> String {
        let lat = String(format: "%.4f° %@", abs(latitude), latitude >= 0 ? "N" : "S")
        let lon = String(format: "%.4f° %@", abs(longitude), longitude >= 0 ? "E" : "W")
        return "\(lat), \(lon)"
    }

    /// Roman numeral for an intensity value (rounded), "I" to "XII". Nil when absent or below 1.
    static func roman(_ intensity: Double?) -> String? {
        guard let intensity else { return nil }
        let value = Int(intensity.rounded())
        guard (1...12).contains(value) else { return nil }
        return ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"][value - 1]
    }

    /// Plain words for a Modified Mercalli intensity, as USGS describes them.
    static func intensityWords(_ intensity: Double?) -> String? {
        guard let intensity else { return nil }
        switch Int(intensity.rounded()) {
        case 1: return String(localized: "Not felt")
        case 2...3: return String(localized: "Weak")
        case 4: return String(localized: "Light shaking")
        case 5: return String(localized: "Moderate shaking")
        case 6: return String(localized: "Strong shaking")
        case 7: return String(localized: "Very strong shaking")
        case 8: return String(localized: "Severe shaking")
        case 9: return String(localized: "Violent shaking")
        case 10...12: return String(localized: "Extreme shaking")
        default: return nil
        }
    }

    /// Great-circle distance in kilometers.
    static func kilometersBetween(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r = 6371.0088
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180, dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    static let gregorian = Calendar(identifier: .gregorian)
}
