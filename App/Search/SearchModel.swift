import CoreLocation
import Foundation
import Observation

/// The Search tab's state: the place search, the chosen origin and its filters, and the events found.
@MainActor
@Observable
final class SearchModel {
    enum Phase: Equatable {
        case idle, loading, loaded, failed(String)
    }

    /// The search field. A non-blank change marks a place search as pending at once, so the list shows
    /// "Finding places" rather than a one-frame "No Results" before `.task(id: text)` starts. Typing is another
    /// choice in the making, so it stops a location lookup still on its way.
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            matching = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if matching { cancelLocate() }
        }
    }
    private(set) var matches: [AlertPlace] = []
    /// A place search is waiting out the debounce or in flight.
    private(set) var matching = false

    private(set) var origin: SearchOrigin?
    /// Counts choices of an origin, so the view can close the search field after each one, however it was made.
    private(set) var choiceCount = 0
    var radius: Double = 100
    var window: SearchWindow = .month
    var minMagnitude: Double = 0
    var eventType: SearchEventType = .earthquakes
    var sort: QuakeSort = .time

    /// A one-time location fix for "Current Location" is in flight.
    private(set) var locating = false
    private(set) var locationProblem: LocationProblem?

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
    /// The location lookup in flight. Any other choice cancels it, so a fix that arrives late never replaces it.
    private var locateTask: Task<Void, Never>?

    init(recentStore: RecentSearches = RecentSearches(), api: APIClient = .shared) {
        self.recentStore = recentStore
        self.api = api
        recents = recentStore.load()
    }

    var request: SearchRequest? {
        origin.map {
            SearchRequest(
                origin: $0, radius: radius, window: window, minMagnitude: minMagnitude,
                eventType: eventType, sort: sort, units: SharedSettings.units
            )
        }
    }

    // MARK: - Origins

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

    /// Searches around `place`. `remember` adds it to the recent searches.
    func choose(_ place: AlertPlace, remember: Bool = true) {
        setOrigin(.place(place))
        if remember { recents = recentStore.add(place) }
    }

    /// Searches the whole world, with no radius.
    func chooseAnywhere() {
        setOrigin(.anywhere)
    }

    /// Reads the location once (asking for permission the first time) and searches around it. The location
    /// isn't saved with the recent searches.
    func useCurrentLocation() {
        locateTask?.cancel()
        locationProblem = nil
        locating = true
        locateTask = Task { await locate() }
    }

    private func locate() async {
        switch await CurrentLocation.find() {
        case .found(let place):
            choose(place, remember: false)
        case .failed(let problem):
            locationProblem = problem
            locating = false
        case nil:
            break
        }
    }

    /// Stops a location lookup still on its way, because the person has started another choice (typing a place
    /// or entering coordinates), so a late fix never replaces it.
    func cancelLocate() {
        locateTask?.cancel()
        locateTask = nil
        locating = false
    }

    private func setOrigin(_ origin: SearchOrigin) {
        cancelLocate()
        locationProblem = nil
        self.origin = origin
        text = ""
        matches = []
        choiceCount += 1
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
