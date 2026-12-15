import Foundation
import Observation

/// The Search tab's state: the place search, the chosen place and its filters, and the quakes near it.
@MainActor
@Observable
final class SearchModel {
    enum Phase: Equatable {
        case idle, loading, loaded, failed(String)
    }

    /// The search field. A non-blank change marks a place search as pending at once, so the list shows
    /// "Finding places" rather than a one-frame "No Results" before `.task(id: text)` starts.
    var text = "" {
        didSet {
            if text != oldValue { matching = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }
    private(set) var matches: [AlertPlace] = []
    /// A place search is waiting out the debounce or in flight.
    private(set) var matching = false

    private(set) var place: AlertPlace?
    var radius: Double = 100
    var window: SearchWindow = .month
    var minMagnitude: Double = 0

    private(set) var phase: Phase = .idle
    private(set) var results = SearchResults()
    private(set) var entries: [MergedQuake] = []
    /// Why the next page failed, shown with a retry in place of the loading row.
    var moreError: String?

    private(set) var recents: [AlertPlace]

    private let recentStore: RecentSearches
    private let api: APIClient
    /// The request `results` belong to; a new request with the same value isn't fetched again.
    private var loadedRequest: SearchRequest?
    /// Counts first-page loads, so a superseded load (A, then B, then A again) never clears or overwrites
    /// the state of the newest one.
    private var loadGeneration = 0

    init(recentStore: RecentSearches = RecentSearches(), api: APIClient = .shared) {
        self.recentStore = recentStore
        self.api = api
        recents = recentStore.load()
    }

    var request: SearchRequest? {
        place.map {
            SearchRequest(place: $0, radius: radius, window: window, minMagnitude: minMagnitude, units: SharedSettings.units)
        }
    }

    // MARK: - Places

    /// Finds places for the current text after a short pause. Run with `.task(id: text)` so typing cancels it.
    func findPlaces() async {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            matches = []
            matching = false
            return
        }
        matching = true
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = await Places.search(query)
        guard !Task.isCancelled else { return }
        matches = found
        matching = false
    }

    func choose(_ place: AlertPlace) {
        self.place = place
        text = ""
        matches = []
        recents = recentStore.add(place)
    }

    func clearRecents() {
        recentStore.clear()
        recents = []
    }

    // MARK: - Quakes

    /// Fetches the first page for `request` unless it is already loaded.
    func load(_ request: SearchRequest) async {
        guard request != loadedRequest else { return }
        loadedRequest = request
        loadGeneration += 1
        let generation = loadGeneration
        phase = .loading
        results = SearchResults()
        entries = []
        moreError = nil
        do {
            let page = try await api.earthquakes(request.query(start: 0))
            var next = SearchResults()
            next.append(page: page)
            let merged = await SearchResults.merged(next.quakes)
            guard isLatest(generation, request) else { return abandon(generation) }
            results = next
            entries = merged
            phase = .loaded
        } catch {
            guard isLatest(generation, request) else { return abandon(generation) }
            loadedRequest = nil
            phase = .failed(error.localizedDescription)
        }
    }

    /// Fetches the next page. Run from the loading row at the end of the list.
    func loadMore() async {
        guard let request, request == loadedRequest, phase == .loaded, results.hasMore else { return }
        let start = results.nextStart
        do {
            let page = try await api.earthquakes(request.query(start: start))
            var next = results
            next.append(page: page)
            let merged = await SearchResults.merged(next.quakes)
            guard isCurrent(request), start == results.nextStart else { return }
            results = next
            entries = merged
        } catch {
            guard isCurrent(request) else { return }
            moreError = error.localizedDescription
        }
    }

    private func isCurrent(_ request: SearchRequest) -> Bool {
        !Task.isCancelled && request == self.request
    }

    private func isLatest(_ generation: Int, _ request: SearchRequest) -> Bool {
        generation == loadGeneration && isCurrent(request)
    }

    /// The newest first page stopped early (the tab went away), so it is fetched again next time. An older
    /// load leaves `loadedRequest` alone: it belongs to the newer load.
    private func abandon(_ generation: Int) {
        if generation == loadGeneration { loadedRequest = nil }
    }
}
