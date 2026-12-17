import Foundation

/// Base URL and bearer key from the git-ignored APIInfo/apiInfo.plist bundled into the app and the widget.
/// The key is this version's own revocable key ("iOS 1.3"); it never appears in source.
struct APIConfig: Sendable {
    let baseURL: URL
    let apiKey: String

    static let bundled: APIConfig = {
        let fallback = APIConfig(baseURL: URL(string: "https://api.everyearthquake.com/")!, apiKey: "")
        guard let url = Bundle.main.url(forResource: "apiInfo", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let base = (plist["baseURL"] as? String).flatMap(URL.init(string:)),
              let key = plist["apiKey"] as? String
        else { return fallback }
        return APIConfig(baseURL: base, apiKey: key)
    }()
}

/// Which way a sort runs. Raw values are the API's `order` values; the API defaults to descending.
enum SortDirection: String, Sendable {
    case descending = "DESC"
    case ascending = "ASC"
}

/// Feed sort orders. Raw values are saved with filters, so they never change. Each is the API's `orderBy`
/// value except `oldest`, which asks for `orderBy=time` with `order=ASC`.
enum QuakeSort: String, Codable, CaseIterable, Sendable, Identifiable {
    case time
    case oldest
    case magnitude
    case felt
    case significance = "sig"
    /// USGS's instrument estimate of the strongest shaking (MMI).
    case shaking = "mmi"
    /// What people reported feeling (CDI), then the number of reports.
    case feltIntensity = "cdi DESC,felt"

    var id: String { rawValue }

    /// The API's `orderBy` value.
    var orderBy: String { self == .oldest ? QuakeSort.time.rawValue : rawValue }

    var direction: SortDirection { self == .oldest ? .ascending : .descending }

    /// True for the two time orders, whose feeds read as a timeline.
    var isChronological: Bool { self == .time || self == .oldest }

    /// The picker label.
    var label: String {
        switch self {
        case .time: String(localized: "Newest")
        case .oldest: String(localized: "Oldest")
        case .magnitude: String(localized: "Strongest")
        case .felt: String(localized: "Most felt")
        case .significance: String(localized: "Most significant")
        case .shaking: String(localized: "Strongest shaking")
        case .feltIntensity: String(localized: "Felt intensity")
        }
    }

    /// The order in a filter summary: "Strongest first", "Highest felt intensity first".
    var summaryText: String {
        switch self {
        case .time: String(localized: "Newest first")
        case .oldest: String(localized: "Oldest first")
        case .magnitude: String(localized: "Strongest first")
        case .felt: String(localized: "Most felt first")
        case .significance: String(localized: "Most significant first")
        case .shaking: String(localized: "Strongest shaking first")
        case .feltIntensity: String(localized: "Highest felt intensity first")
        }
    }
}

/// One `GET earthquakes` request. Either `interval` (ISO 8601 duration, e.g. "P1D") or both dates; with
/// neither (`interval: nil` and no dates) it covers all of USGS's history.
/// `GET earthquakeCounts` takes the same filters and ignores the sort and paging.
struct QuakeQuery: Equatable, Sendable {
    var interval: String? = "P1D"
    /// An ISO 8601 date ("yyyy-MM-dd", UTC) or date-time, used with `endDate` instead of `interval`.
    var startDate: String?
    var endDate: String?
    var minMagnitude: Double?
    /// Exclusive: only events below this magnitude.
    var maxMagnitude: Double?
    /// USGS event type, e.g. "earthquake". Nil returns every type (quarry blasts, explosions…).
    var type: String?
    var sort: QuakeSort = .time
    /// At most 1000, or 100 when `radius` is set.
    var count: Int = 200
    var start: Int = 0
    var latitude: Double?
    var longitude: Double?
    var radius: Double?
    var units: DistanceUnit?

    /// The sort's direction; sent as `order=ASC` only when ascending, since the API defaults to descending.
    var order: SortDirection { sort.direction }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let startDate, let endDate {
            items += [URLQueryItem(name: "startDate", value: startDate), URLQueryItem(name: "endDate", value: endDate)]
        } else if let interval {
            items.append(URLQueryItem(name: "interval", value: interval))
        }
        if let minMagnitude, minMagnitude > 0 { items.append(URLQueryItem(name: "magnitude", value: String(minMagnitude))) }
        if let maxMagnitude { items.append(URLQueryItem(name: "maxMagnitude", value: String(maxMagnitude))) }
        if let type { items.append(URLQueryItem(name: "type", value: type)) }
        items.append(URLQueryItem(name: "orderBy", value: sort.orderBy))
        if order == .ascending { items.append(URLQueryItem(name: "order", value: order.rawValue)) }
        items.append(URLQueryItem(name: "count", value: String(radius == nil ? min(count, 1000) : min(count, 100))))
        items.append(URLQueryItem(name: "start", value: String(start)))
        if let latitude, let longitude, let radius {
            items += [
                URLQueryItem(name: "latitude", value: String(latitude)),
                URLQueryItem(name: "longitude", value: String(longitude)),
                URLQueryItem(name: "radius", value: String(radius)),
                URLQueryItem(name: "units", value: (units ?? .miles).rawValue),
            ]
        }
        return items
    }
}

/// What `GET earthquakes/{id}` found.
enum QuakeLookup: Sendable, Equatable {
    /// The event. Its `id` differs from the one asked for when USGS merged that id into this event.
    case found(Quake)
    /// USGS retracted the event.
    case retracted
    case notFound
}

/// The settings the server holds for this device (`POST token/lookup`). The token itself is never returned.
struct TokenRecord: Decodable, Equatable, Sendable {
    let uuid: String?
    let debug: Int?
    let sendPush: Int?
    let magnitude: Double?
    let location: Int?
    let radius: Double?
    let units: String?
    let latitude: Double?
    let longitude: Double?
    /// Alerts in a row Apple refused; 0 after a delivered one.
    let consecutiveErrors: Int?
    /// UTC "yyyy-MM-ddTHH:mm:ss" of the last change.
    let updated: String?
}

/// Everything `POST token` stores. The server replaces every setting on each call.
struct TokenRegistration: Encodable, Equatable, Sendable {
    let token: String
    /// 1 for a development build (sandbox APNs), 0 for TestFlight and the App Store.
    let debug: Int
    let uuid: String?
    let sendPush: Int
    let magnitude: Double
    let location: Int
    let latitude: Double?
    let longitude: Double?
    let radius: Double?
    let units: String?
}

/// The outcome of `POST token/test`.
enum TestPushResult: Sendable, Equatable {
    case sent
    /// Apple refused the token; the server deleted the row, so the device must register again.
    case tokenRejected
    /// The server has no row for this token.
    case notRegistered
    /// Apple failed or did not answer within 10 seconds.
    case apnsError(String)
}

enum APIError: LocalizedError, Equatable {
    case offline
    case server(status: Int, code: String, message: String)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .offline: String(localized: "Can't reach Every Earthquake. Check your connection and try again.")
        case .server(_, _, let message): message.nonEmpty ?? String(localized: "The server had a problem. Try again shortly.")
        case .unreadable: String(localized: "The server sent something unexpected. Try again shortly.")
        }
    }
}

/// The API's envelope: `data` is always a list.
struct Envelope<T: Decodable & Sendable>: Decodable, Sendable {
    let httpStatus: Int?
    let errorCode: String?
    let friendlyError: String?
    let data: [T]
}

private struct EmptyRecord: Decodable, Sendable {}
private struct BandCountRecord: Decodable, Sendable {
    let band: Int
    let count: Int
}
private struct UUIDRecord: Decodable, Sendable { let uuid: String? }

/// The Every Earthquake API. Stateless and safe to use from any task.
struct APIClient: Sendable {
    let config: APIConfig
    let session: URLSession

    init(config: APIConfig = .bundled, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    static let shared = APIClient()

    func earthquakes(_ query: QuakeQuery) async throws -> [Quake] {
        let (data, status) = try await send(path: "earthquakes", query: query.queryItems)
        return try decode(Quake.self, data: data, status: status)
    }

    /// How many events matching `query` fall in each band, over the whole range rather than one page. Leaves out
    /// bands with none, Micro to Major.
    func bandCounts(_ query: QuakeQuery) async throws -> [BandCount] {
        var items = query.queryItems
        items.removeAll { ["orderBy", "order", "count", "start"].contains($0.name) }
        let (data, status) = try await send(path: "earthquakeCounts", query: items)
        return try decode(BandCountRecord.self, data: data, status: status)
            .compactMap { record in
                guard record.count > 0, let band = Band(rawValue: record.band) else { return nil }
                return BandCount(band: band, count: record.count)
            }
            .sorted { $0.band < $1.band }
    }

    func earthquake(id: String) async throws -> QuakeLookup {
        // USGS ids are letters, digits, "-" and "_"; anything else can't exist on the server.
        guard !id.isEmpty, id.count <= 64, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            return .notFound
        }
        let (data, status) = try await send(path: "earthquakes/\(id)")
        if status == 404 {
            let envelope = try? JSONDecoder().decode(Envelope<EmptyRecord>.self, from: data)
            return envelope?.errorCode == "deleted" ? .retracted : .notFound
        }
        return try decode(Quake.self, data: data, status: status).first.map(QuakeLookup.found) ?? .notFound
    }

    /// The latest quake within 100 miles of a point, if any.
    func latestNear(latitude: Double, longitude: Double) async throws -> Quake? {
        let items = [URLQueryItem(name: "latitude", value: String(latitude)), URLQueryItem(name: "longitude", value: String(longitude))]
        let (data, status) = try await send(path: "latestEarthquakeNearMe", query: items)
        return try decode(Quake.self, data: data, status: status).first
    }

    /// Registers or updates this device. Returns the server's new uuid on first registration.
    @discardableResult
    func register(_ registration: TokenRegistration) async throws -> String? {
        let (data, status) = try await send(path: "token", method: "POST", body: try JSONEncoder().encode(registration))
        return try decode(UUIDRecord.self, data: data, status: status).first?.uuid
    }

    /// The settings the server holds for this APNs token, or nil when it has none.
    func lookup(token: String) async throws -> TokenRecord? {
        let (data, status) = try await send(path: "token/lookup", method: "POST", body: try JSONEncoder().encode(["token": token]))
        if status == 404 { return nil }
        return try decode(TokenRecord.self, data: data, status: status).first
    }

    func sendTestPush(token: String) async throws -> TestPushResult {
        let (data, status) = try await send(path: "token/test", method: "POST", body: try JSONEncoder().encode(["token": token]))
        switch status {
        case 200: return .sent
        case 404: return .notRegistered
        case 410: return .tokenRejected
        default:
            let envelope = try? JSONDecoder().decode(Envelope<EmptyRecord>.self, from: data)
            return .apnsError(envelope?.friendlyError?.nonEmpty ?? String(localized: "Apple didn't accept the test alert."))
        }
    }

    // MARK: - Transport

    /// The request URL. URLComponents leaves "+" bare in a query, and servers read a bare "+" as a space, so it is
    /// encoded: a date such as "2026-01-01T00:00:00+05:30" must arrive with its offset intact.
    static func url(baseURL: URL, path: String, query: [URLQueryItem] = []) -> URL {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        return components.url!
    }

    private func send(path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil) async throws -> (Data, Int) {
        var request = URLRequest(url: Self.url(baseURL: config.baseURL, path: path, query: query))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw APIError.offline
        }
    }

    private func decode<T: Decodable & Sendable>(_ type: T.Type, data: Data, status: Int) throws -> [T] {
        guard (200..<300).contains(status) else {
            let envelope = try? JSONDecoder().decode(Envelope<EmptyRecord>.self, from: data)
            throw APIError.server(status: status, code: envelope?.errorCode ?? "", message: envelope?.friendlyError ?? "")
        }
        do {
            return try JSONDecoder().decode(Envelope<T>.self, from: data).data
        } catch {
            throw APIError.unreadable
        }
    }
}
