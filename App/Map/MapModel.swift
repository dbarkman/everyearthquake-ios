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
    /// Merged quakes, smallest first so larger ones draw on top. Always belongs to `loadedWindow`.
    private(set) var entries: [MergedQuake] = []
    private(set) var phase: Phase = .idle
    private(set) var loadedAt: Date?
    private(set) var loadedWindow: MapWindow?

    private let api: APIClient
    /// Bumped by every load, so only the newest one may change state.
    private var generation = 0

    init(api: APIClient = .shared) {
        self.api = api
    }

    var isLoading: Bool { phase == .loading }

    /// Loads the selected window when nothing is loaded for it or the data is older than a minute.
    func refreshIfNeeded(now: Date = .now) async {
        guard MapGeometry.needsReload(loadedAt: loadedAt, loadedWindow: loadedWindow, window: window, now: now) else { return }
        await load()
    }

    /// Loads every page of the selected window. Switching to another window clears the old window's markers
    /// first, so the map never shows one window's quakes under the other's chip and legend. Only the newest load
    /// changes state; a cancelled one puts the phase back so the spinner never sticks.
    func load() async {
        generation += 1
        let ticket = generation
        let requested = window
        if loadedWindow != requested {
            entries = []
            loadedWindow = nil
            loadedAt = nil
        }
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
            guard ticket == generation else { return }
            guard !Task.isCancelled, requested == window else { return settleAfterCancel() }
            entries = MapGeometry.drawingOrder(DuplicateMerger.merge(quakes))
            loadedAt = .now
            loadedWindow = requested
            phase = .loaded
        } catch {
            guard ticket == generation else { return }
            guard !Task.isCancelled, requested == window else { return settleAfterCancel() }
            phase = .failed(error.localizedDescription)
        }
    }

    /// A cancelled load leaves whatever was loaded before it in place.
    private func settleAfterCancel() {
        phase = loadedWindow == nil ? .idle : .loaded
    }
}
