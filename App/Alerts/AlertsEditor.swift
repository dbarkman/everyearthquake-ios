import Foundation
import Observation

/// Where the Alerts tab saves settings. `AlertsStore` is the real one.
@MainActor
protocol AlertPrefsSaving: AnyObject {
    var prefs: AlertPrefs { get }
    func update(_ next: AlertPrefs) async
}

extension AlertsStore: AlertPrefsSaving {}

/// Holds the settings the form shows and coalesces edits into one save.
///
/// Each edit changes the draft at once, so the form responds immediately, and is remembered as a change.
/// After a short pause the changes are applied to the store's current settings (so a change the store made
/// meanwhile, such as turning alerts on, is kept) and saved with one `update`.
@MainActor
@Observable
final class AlertsEditor {
    private(set) var draft = AlertPrefs()

    @ObservationIgnored private var pending: [(inout AlertPrefs) -> Void] = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let delay: Duration

    init(delay: Duration = .milliseconds(400)) {
        self.delay = delay
    }

    /// Takes the store's settings unless edits are waiting to be saved.
    func adopt(_ prefs: AlertPrefs) {
        guard pending.isEmpty else { return }
        draft = prefs
    }

    func edit(_ change: @escaping (inout AlertPrefs) -> Void, saveTo store: any AlertPrefsSaving) {
        change(&draft)
        pending.append(change)
        generation += 1
        let mine = generation
        Task {
            try? await Task.sleep(for: delay)
            // A later edit restarts the pause. Stale waits end here rather than being cancelled, so a save
            // already under way is never cancelled mid-request.
            guard mine == generation else { return }
            await flush(to: store)
        }
    }

    /// Saves the waiting edits now, as one update.
    func flush(to store: any AlertPrefsSaving) async {
        guard !pending.isEmpty else { return }
        var next = store.prefs
        for change in pending { change(&next) }
        pending = []
        await store.update(next)
    }
}
