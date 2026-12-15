import Foundation
import Observation

/// What the Map tab plots: one window of quakes, duplicates merged, in drawing order.
@MainActor
@Observable
final class MapModel {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    var window: MapWindow = .day
    /// Merged quakes, smallest first so larger ones draw on top.
    private(set) var entries: [MergedQuake] = []
    private(set) var phase: Phase = .idle
    private(set) var loadedAt: Date?
    private(set) var loadedWindow: MapWindow?

    private let api: APIClient

    init(api: APIClient = .shared) {
        self.api = api
    }

    var isLoading: Bool { phase == .loading }

    /// Loads the selected window when nothing is loaded for it or the data is older than a minute.
    func refreshIfNeeded(now: Date = .now) async {
        guard MapGeometry.needsReload(loadedAt: loadedAt, loadedWindow: loadedWindow, window: window, now: now) else { return }
        await load()
    }

    /// Loads every page of the selected window. A cancelled load (the window changed) leaves the state alone.
    func load() async {
        let requested = window
        phase = .loading
        do {
            var quakes: [Quake] = []
            var query = requested.query
            while true {
                let page = try await api.earthquakes(query)
                quakes += page
                guard page.count == query.count else { break }
                query.start += page.count
            }
            guard !Task.isCancelled, requested == window else { return }
            entries = MapGeometry.drawingOrder(DuplicateMerger.merge(quakes))
            loadedAt = .now
            loadedWindow = requested
            phase = .loaded
        } catch {
            guard !Task.isCancelled, requested == window else { return }
            phase = .failed(error.localizedDescription)
        }
    }
}
