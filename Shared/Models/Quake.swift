import Foundation

/// One USGS event as the Every Earthquake API returns it (bearer-key shape: typed numbers, nulls).
///
/// Every field but `id` decodes leniently, so one odd record never blanks a page.
struct Quake: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let magnitude: Double?
    let magType: String?
    let type: String
    let title: String?
    /// Origin time, epoch milliseconds (UTC).
    let time: Int64
    /// USGS's last revision, epoch milliseconds.
    let updated: Int64?
    let url: String?
    let felt: Int?
    let cdi: Double?
    let mmi: Double?
    let alert: String?
    let status: String?
    let tsunami: Int?
    let sig: Int?
    let net: String?
    /// Comma-wrapped list of every network id USGS associates with this event, e.g. ",ci123,us456,".
    let ids: String?
    /// Comma-wrapped list of contributing networks, e.g. ",ci,us,".
    let sources: String?
    let depth: Double?
    let latitude: Double
    let longitude: Double
    /// USGS place, e.g. "6 km N of Lake Henshaw, CA".
    let place: String?
    let distanceKM: Double?
    let placeOnly: String?
    // BigDataCloud reverse geocode. Empty or nil until the backend has enriched the event.
    let continent: String?
    let country: String?
    let subnational: String?
    let city: String?
    let locality: String?
    /// IANA zone identifier at the epicenter, e.g. "America/Los_Angeles" or "Etc/GMT-10".
    let timezone: String?

    init(
        id: String, magnitude: Double?, magType: String? = nil, type: String = "earthquake",
        title: String? = nil, time: Int64, updated: Int64? = nil, url: String? = nil,
        felt: Int? = nil, cdi: Double? = nil, mmi: Double? = nil, alert: String? = nil,
        status: String? = nil, tsunami: Int? = nil, sig: Int? = nil, net: String? = nil,
        ids: String? = nil, sources: String? = nil, depth: Double? = nil,
        latitude: Double, longitude: Double, place: String? = nil, distanceKM: Double? = nil,
        placeOnly: String? = nil, continent: String? = nil, country: String? = nil,
        subnational: String? = nil, city: String? = nil, locality: String? = nil,
        timezone: String? = nil
    ) {
        self.id = id; self.magnitude = magnitude; self.magType = magType; self.type = type
        self.title = title; self.time = time; self.updated = updated; self.url = url
        self.felt = felt; self.cdi = cdi; self.mmi = mmi; self.alert = alert
        self.status = status; self.tsunami = tsunami; self.sig = sig; self.net = net
        self.ids = ids; self.sources = sources; self.depth = depth
        self.latitude = latitude; self.longitude = longitude; self.place = place
        self.distanceKM = distanceKM; self.placeOnly = placeOnly; self.continent = continent
        self.country = country; self.subnational = subnational; self.city = city
        self.locality = locality; self.timezone = timezone
    }

    enum CodingKeys: String, CodingKey {
        case id, magnitude, magType, type, title, time, updated, url, felt, cdi, mmi, alert
        case status, tsunami, sig, net, ids, sources, depth, latitude, longitude, place
        case distanceKM, placeOnly, continent, country, subnational, city, locality, timezone
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        magnitude = c.lenientDouble(.magnitude)
        magType = c.lenientString(.magType)
        type = c.lenientString(.type) ?? "earthquake"
        title = c.lenientString(.title)
        time = c.lenientInt64(.time) ?? 0
        updated = c.lenientInt64(.updated)
        url = c.lenientString(.url)
        felt = c.lenientInt64(.felt).map { Int($0) }
        cdi = c.lenientDouble(.cdi)
        mmi = c.lenientDouble(.mmi)
        alert = c.lenientString(.alert)
        status = c.lenientString(.status)
        tsunami = c.lenientInt64(.tsunami).map { Int($0) }
        sig = c.lenientInt64(.sig).map { Int($0) }
        net = c.lenientString(.net)
        ids = c.lenientString(.ids)
        sources = c.lenientString(.sources)
        depth = c.lenientDouble(.depth)
        latitude = c.lenientDouble(.latitude) ?? 0
        longitude = c.lenientDouble(.longitude) ?? 0
        place = c.lenientString(.place)
        distanceKM = c.lenientDouble(.distanceKM)
        placeOnly = c.lenientString(.placeOnly)
        continent = c.lenientString(.continent)
        country = c.lenientString(.country)
        subnational = c.lenientString(.subnational)
        city = c.lenientString(.city)
        locality = c.lenientString(.locality)
        timezone = c.lenientString(.timezone)
    }
}

extension Quake {
    /// Origin time as a `Date`.
    var date: Date { Date(timeIntervalSince1970: TimeInterval(time) / 1000) }

    var band: Band { Band(magnitude: magnitude) }

    /// Number of networks that reported this event (at least 1).
    var sourceCount: Int {
        max(1, (sources ?? "").split(separator: ",").count)
    }

    /// Every network id USGS lists for this event, including `id`.
    var allIDs: Set<String> {
        var set = Set((ids ?? "").split(separator: ",").map(String.init))
        set.insert(id)
        return set
    }

    /// The zone at the epicenter. Uses the BigDataCloud zone when the backend has one, otherwise a
    /// whole-hour offset from the longitude (marked approximate by `isApproximateTimeZone`).
    var epicenterTimeZone: TimeZone {
        if let id = timezone, !id.isEmpty, let zone = TimeZone(identifier: id) { return zone }
        let hours = Int((longitude / 15).rounded())
        return TimeZone(secondsFromGMT: hours * 3600) ?? .gmt
    }

    var isApproximateTimeZone: Bool {
        guard let id = timezone, !id.isEmpty else { return true }
        return TimeZone(identifier: id) == nil
    }

    /// The BigDataCloud place line, most specific first ("Van Horn, Texas, United States").
    /// Nil until the backend has enriched the event.
    var bdcLine: String? {
        let parts = [city?.nonEmpty ?? locality?.nonEmpty, subnational?.nonEmpty, country?.nonEmpty]
            .compactMap { $0 }
        var unique: [String] = []
        for part in parts where !unique.contains(part) { unique.append(part) }
        return unique.isEmpty ? nil : unique.joined(separator: ", ")
    }

    /// The title place for rows and Detail: USGS's place ("6 km N of Lake Henshaw, CA"), else the BDC line.
    var displayPlace: String {
        place?.nonEmpty ?? bdcLine ?? String(format: "%.2f, %.2f", latitude, longitude)
    }

    /// USGS flags possible tsunami review with `tsunami == 1`. It is not a warning.
    var hasTsunamiFlag: Bool { tsunami == 1 }

    var eventPageURL: URL? { url.flatMap(URL.init(string:)) }

    /// USGS's "Did You Feel It?" form for this event.
    var feltReportURL: URL? { url.flatMap { URL(string: $0 + "/tellus") } }
}

extension String {
    /// Nil for an empty or whitespace-only string.
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension KeyedDecodingContainer {
    func lenientString(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return String(d) }
        return nil
    }

    func lenientDouble(_ key: Key) -> Double? {
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return d }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Double(s) }
        return nil
    }

    func lenientInt64(_ key: Key) -> Int64? {
        if let i = try? decodeIfPresent(Int64.self, forKey: key) { return i }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return Int64(d) }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Int64(s) ?? Double(s).map { Int64($0) } }
        return nil
    }
}
