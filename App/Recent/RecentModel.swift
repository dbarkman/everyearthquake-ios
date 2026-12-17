import CoreLocation
import Foundation
import Observation

/// The Recent feed: the window, saved filters, the chosen band, merged entries, band counts for the whole window,
/// paging and the "Latest near" quake.
@MainActor
@Observable
final class RecentModel {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    enum Paging: Equatable {
        case idle
        case loading
        case failed(String)
        case exhausted
    }

    /// What the feed shows: a change reloads from the first page.
    struct Key: Hashable {
        var window: RecentWindow
        var filters: RecentFilters
        var band: Band?
    }

    /// The newest quake near the alert place or the last known location.
    struct LatestNear: Equatable {
        /// "Phoenix, AZ", or nil when the place has no name.
        let placeName: String?
        let quake: Quake
    }

    static let pageSize = 200
    static let staleAfter: TimeInterval = 60

    var window: RecentWindow = .day
    private(set) var filters: RecentFilters
    /// The band chip that is on: the feed lists only that band. Stays on across windows until cleared.
    private(set) var band: Band?

    private(set) var entries: [MergedQuake] = []
    /// The feed by day when sorted by time (in feed order); empty otherwise.
    private(set) var sections: [DaySection] = []
    /// Every quake in the window by band, counted by the server, not just the pages loaded.
    private(set) var bandCounts: [BandCount] = []
    private(set) var strongest: MergedQuake?
    private(set) var phase: Phase = .loading
    private(set) var paging: Paging = .idle
    private(set) var latestNear: LatestNear?
    /// Bumped each time the entries change, a cheap value to animate on.
    private(set) var revision = 0

    private var feed = FeedAccumulator()
    private var topQuake: Quake?
    private var loadedKey: Key?
    /// The span the loaded feed covers; its next pages read the same span.
    private var loadedRange: RecentRange?
    /// The server's counts for `loadedKey`'s window and filters, nil until they arrive or when they failed.
    private var serverCounts: [BandCount]?
    private var lastLoaded: Date?
    /// Bumped by every reload, so a slower earlier response never overwrites a newer one.
    private var generation = 0
    /// The newest reload that has finished. While it trails `generation` a reload is in flight, and the next
    /// page would be read at the old feed's offset into the new feed, so `loadMore` waits.
    private var settledGeneration = 0

    private let defaults: UserDefaults
    private let fetch: @Sendable (QuakeQuery) async throws -> [Quake]
    private let count: @Sendable (QuakeQuery) async throws -> [BandCount]

    init(
        defaults: UserDefaults = .standard,
        fetch: @escaping @Sendable (QuakeQuery) async throws -> [Quake] = { try await APIClient.shared.earthquakes($0) },
        count: @escaping @Sendable (QuakeQuery) async throws -> [BandCount] = { try await APIClient.shared.bandCounts($0) }
    ) {
        self.defaults = defaults
        self.fetch = fetch
        self.count = count
        filters = RecentFilters.load(from: defaults)
    }

    var key: Key { Key(window: window, filters: filters, band: band) }

    /// Day headers only make sense when the feed runs by time, newest or oldest first.
    var groupsByDay: Bool { (loadedKey ?? key).filters.sort.isChronological }

    /// Changes as each page lands or a reload finishes, so the end-of-feed loader runs again while it stays on screen.
    var pageKey: PageKey { PageKey(generation: settledGeneration, received: feed.receivedCount) }

    struct PageKey: Hashable {
        let generation: Int
        let received: Int
    }

    /// Saves new filters; the view reloads because `key` changed.
    func apply(_ next: RecentFilters) {
        guard next != filters else { return }
        filters = next
        next.save(to: defaults)
        if let band, !next.allows(band) { self.band = nil }
    }

    /// Shows only `band`'s quakes, or every band when nil. The view reloads because `key` changed.
    func select(_ next: Band?) {
        band = next
    }

    /// Runs whenever the feed appears or `key` changes. Keeps what is on screen when nothing changed.
    func activate(now: Date = .now) async {
        if loadedKey == key {
            await refreshIfStale(now: now)
        } else {
            await reload(clearing: true, now: now)
        }
    }

    /// The foreground check: reload in place when the last load is over a minute old.
    func refreshIfStale(now: Date = .now) async {
        guard phase != .loading, RecentFeed.isStale(lastLoaded: lastLoaded, now: now, maxAge: Self.staleAfter) else { return }
        await reload(clearing: false, now: now)
    }

    /// Loads the first page. `clearing` empties the feed first (a new window or filters); otherwise the current
    /// entries stay until the new ones arrive (pull to refresh, returning to the app).
    func reload(clearing: Bool, now: Date = .now) async {
        generation += 1
        let current = generation
        defer { if current == generation { settledGeneration = current } }
        let key = key
        let range = key.window.range(now: now)
        if clearing {
            // Choosing a band keeps the counts on screen: they cover every band, so only a new window or filters
            // change them.
            if loadedKey.map({ $0.window != key.window || $0.filters != key.filters }) ?? true {
                serverCounts = nil
            }
            feed = FeedAccumulator()
            topQuake = nil
            loadedKey = nil
            loadedRange = nil
            paging = .idle
            publish()
        } else if paging == .loading {
            // That page belongs to the feed this reload replaces; its result is dropped, so free the footer.
            paging = .idle
        }
        if entries.isEmpty { phase = .loading }

        let fetch = fetch
        let count = count
        let wantsTop = key.filters.sort != .magnitude
        let topQuery = key.filters.strongestQuery(range: range, band: key.band)
        let countsQuery = key.filters.query(range: range, start: 0, count: 1)
        async let top: Quake? = wantsTop ? (try? await fetch(topQuery))?.first : nil
        async let counts: [BandCount]? = try? await count(countsQuery)
        do {
            let page = try await fetch(key.filters.query(range: range, band: key.band, start: 0, count: Self.pageSize))
            let topResult = await top
            let countsResult = await counts
            guard current == generation else { return }
            var next = FeedAccumulator()
            next.add(page)
            feed = next
            topQuake = topResult
            if let countsResult { serverCounts = countsResult }
            paging = RecentFeed.isLastPage(count: page.count, pageSize: Self.pageSize) ? .exhausted : .idle
            loadedKey = key
            loadedRange = range
            lastLoaded = now
            publish()
            phase = .loaded
        } catch {
            guard current == generation, !Task.isCancelled else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    /// Loads the next page when the end of the feed comes on screen.
    func loadMore() async {
        switch paging {
        case .idle, .failed: break
        case .loading, .exhausted: return
        }
        // A feed kept on screen after a failed refresh can still page; a reload in flight can't.
        guard settledGeneration == generation, let key = loadedKey, let range = loadedRange else { return }
        let current = generation
        paging = .loading
        do {
            let query = key.filters.query(range: range, band: key.band, start: feed.receivedCount, count: Self.pageSize)
            let page = try await fetch(query)
            guard current == generation else { return }
            feed.add(page)
            paging = RecentFeed.isLastPage(count: page.count, pageSize: Self.pageSize) ? .exhausted : .idle
            publish()
        } catch {
            guard current == generation else { return }
            paging = Task.isCancelled ? .idle : .failed(error.localizedDescription)
        }
    }

    /// The entry to open for a quake shown outside the feed (the Strongest card or the Latest near bar).
    func entry(for quake: Quake) -> MergedQuake {
        RecentFeed.entry(for: quake, in: entries)
    }

    /// Finds the newest quake near the alert place, or near the location iOS already has. Never asks for location.
    func loadLatestNear(place: AlertPlace?) async {
        let origin: (name: String?, latitude: Double, longitude: Double)
        if let place {
            origin = (place.name, place.latitude, place.longitude)
        } else if let location = OneShotLocation.shared.cachedLocation {
            let coordinate = location.coordinate
            origin = (await Places.name(latitude: coordinate.latitude, longitude: coordinate.longitude),
                      coordinate.latitude, coordinate.longitude)
        } else {
            latestNear = nil
            return
        }
        do {
            let quake = try await APIClient.shared.latestNear(latitude: origin.latitude, longitude: origin.longitude)
            latestNear = quake.map { LatestNear(placeName: origin.name, quake: $0) }
        } catch {
            // A failed lookup keeps the last answer: the bar is a convenience, not the feed.
        }
    }

    private func publish() {
        revision += 1
        entries = feed.entries
        sections = groupsByDay ? RecentFeed.daySections(entries) : []
        // Without the server's counts, the loaded entries are the counts only once every page is in.
        bandCounts = serverCounts
            ?? (band == nil && paging == .exhausted ? RecentFeed.bandCounts(entries) : [])
        strongest = RecentFeed.strongest(in: entries, top: topQuake)
    }
}
