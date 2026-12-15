import Foundation
import Observation

/// The Search tab's state: the place search, the chosen place and its filters, and the quakes near it.
@MainActor
@Observable
final class SearchModel {
    enum Phase: Equatable {
        case idle, loading, loaded, failed(String)
    }

    /// The search field.
    var text = ""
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
        phase = .loading
        results = SearchResults()
        entries = []
        moreError = nil
        do {
            let page = try await api.earthquakes(request.query(start: 0))
            var next = SearchResults()
            next.append(page: page)
            let merged = await SearchResults.merged(next.quakes)
            guard isCurrent(request) else { return abandon(request) }
            results = next
            entries = merged
            phase = .loaded
        } catch {
            guard isCurrent(request) else { return abandon(request) }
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

    /// A first page that stopped early (the tab went away) is fetched again next time.
    private func abandon(_ request: SearchRequest) {
        if loadedRequest == request { loadedRequest = nil }
    }
}
