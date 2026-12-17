import Foundation

/// A fixed place alerts are limited to. The app never tracks location in the background.
struct AlertPlace: Codable, Hashable, Sendable {
    var name: String
    var latitude: Double
    var longitude: Double

    /// "33.4484° N, 112.0740° W": the exact point, which a geocoded name can sit some way from.
    var coordinatesText: String { QuakeFormat.coordinates(latitude: latitude, longitude: longitude) }
}

/// The person's alert settings. Persisted as JSON; every key decodes with a default so a save from an older
/// build always loads.
struct AlertPrefs: Codable, Equatable, Sendable {
    /// Alerts on or off (the server's `sendPush`).
    var enabled: Bool = false
    /// Whole magnitudes 0 to 9; 0 means every quake.
    var minMagnitude: Double = 5
    /// Limit alerts to quakes within `radius` of `place`.
    var limitToPlace: Bool = false
    var place: AlertPlace?
    var radius: Double = 250
    var units: DistanceUnit = .localeDefault
    /// True after a 1.2 migration whose place was "use my location"; the place comes from the server's stored
    /// coordinates on the first lookup.
    var placeFromServerPending: Bool = false

    static let magnitudeChoices: [Double] = Array(0...9).map(Double.init)

    /// Rough global rates, the same estimates 1.2 showed.
    static func rateText(for magnitude: Double) -> String {
        switch Int(magnitude) {
        case 0: String(localized: "about 350 a day")
        case 1: String(localized: "about 250 a day")
        case 2: String(localized: "about 100 a day")
        case 3: String(localized: "about 50 a day")
        case 4: String(localized: "about 35 a day")
        case 5: String(localized: "about 5 a day")
        case 6: String(localized: "about 4 a week")
        case 7: String(localized: "about 2 a month")
        case 8: String(localized: "1 or 2 a year")
        default: String(localized: "very rare")
        }
    }

    /// True when the place filter is on and has a place to measure from.
    var hasActivePlace: Bool { limitToPlace && place != nil }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AlertPrefs()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
        minMagnitude = try c.decodeIfPresent(Double.self, forKey: .minMagnitude) ?? defaults.minMagnitude
        limitToPlace = try c.decodeIfPresent(Bool.self, forKey: .limitToPlace) ?? defaults.limitToPlace
        place = try c.decodeIfPresent(AlertPlace.self, forKey: .place)
        radius = try c.decodeIfPresent(Double.self, forKey: .radius) ?? defaults.radius
        units = try c.decodeIfPresent(DistanceUnit.self, forKey: .units) ?? defaults.units
        placeFromServerPending = try c.decodeIfPresent(Bool.self, forKey: .placeFromServerPending) ?? false
    }

    /// What the server stores for these settings.
    func registration(token: String, uuid: String?, debug: Int) -> TokenRegistration {
        let usePlace = enabled && hasActivePlace
        return TokenRegistration(
            token: token,
            debug: debug,
            uuid: uuid,
            sendPush: enabled ? 1 : 0,
            magnitude: minMagnitude,
            location: usePlace ? 1 : 0,
            latitude: usePlace ? place?.latitude : nil,
            longitude: usePlace ? place?.longitude : nil,
            radius: usePlace ? radius : nil,
            units: usePlace ? units.rawValue : nil
        )
    }
}

/// Reads the settings 1.2 left in UserDefaults. 1.2 stored the magnitude as a picker label
/// ("M 5 and greater\rabout 5 per day"), the place as "lat,lon" or "use my GPS", and the radius as text.
enum LegacySettings {
    enum Key {
        static let sendPush = "sendPush"
        static let magnitude = "notificationMagnitude"
        static let forLocation = "sendPushForLocation"
        static let automatic = "automaticLocationNotifications"
        static let manual = "manualLocationDataNotifications"
        static let radius = "radiusSelectedNotifications"
        static let units = "unitsSelectedNotifications"
        /// The device's server uuid. 1.3 keeps sending it so the server row carries over.
        static let uuid = "distinctId"
        /// The hex APNs token 1.2 registered with.
        static let apnsToken = "apnsToken"
    }

    /// The 1.3 settings for what 1.2 saved, or nil when 1.2 never saved alert settings on this device.
    static func migrate(from defaults: UserDefaults) -> AlertPrefs? {
        guard defaults.object(forKey: Key.sendPush) != nil || defaults.object(forKey: Key.magnitude) != nil else { return nil }
        var prefs = AlertPrefs()
        prefs.enabled = defaults.bool(forKey: Key.sendPush)
        if let label = defaults.string(forKey: Key.magnitude) {
            prefs.minMagnitude = magnitude(fromLabel: label)
        }
        prefs.limitToPlace = defaults.bool(forKey: Key.forLocation)
        if prefs.limitToPlace {
            if defaults.bool(forKey: Key.automatic) {
                prefs.placeFromServerPending = true
            } else if let manual = defaults.string(forKey: Key.manual), let place = place(fromManual: manual) {
                prefs.place = place
            }
            if let radius = defaults.string(forKey: Key.radius).flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), radius > 0 {
                prefs.radius = radius
            }
            if let units = defaults.string(forKey: Key.units).flatMap(DistanceUnit.init(rawValue:)) {
                prefs.units = units
            }
        }
        return prefs
    }

    /// "M 5 and greater\r…" → 5; "All Magnitudes\r…" → 0.
    static func magnitude(fromLabel label: String) -> Double {
        // Only the first line names the magnitude; the second holds a rate ("about 350 per day").
        let firstLine = label.split(whereSeparator: \.isNewline).first.map(String.init) ?? label
        guard firstLine.hasPrefix("M") else { return 0 }
        let digits = firstLine.drop { !$0.isNumber }.prefix { $0.isNumber }
        return min(9, Double(String(digits)) ?? 0)
    }

    /// "38.79,-123.02" → a place named "Saved place". Nil for anything that isn't two valid coordinates.
    static func place(fromManual text: String) -> AlertPlace? {
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return AlertPlace(name: String(localized: "Saved place"), latitude: lat, longitude: lon)
    }
}
