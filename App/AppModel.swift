import Observation
import SwiftUI

enum AppTab: Hashable {
    case recent, map, alerts, search
}

/// A quake Detail opened from outside the app's own navigation: an alert tap or the widget.
struct ExternalQuake: Identifiable, Equatable {
    let eventID: String
    /// True for an alert tap (the rating prompt never follows an alert's first open).
    let fromAlert: Bool
    var id: String { eventID }
}

/// App-wide navigation state: the selected tab and a quake opened from an alert or the widget.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var tab: AppTab = .recent
    /// Shown as a sheet over whichever tab is selected.
    var externalQuake: ExternalQuake?
    /// The About sheet, opened from the Recent toolbar.
    var showingAbout = false

    func open(_ link: DeepLink) {
        switch link {
        case .quake(let id):
            externalQuake = ExternalQuake(eventID: id, fromAlert: false)
        case .alerts:
            tab = .alerts
        }
    }

    /// An alert tap. A test alert opens the Alerts tab; a quake alert opens that quake.
    func openNotification(eventID: String?, isTest: Bool) {
        if isTest {
            tab = .alerts
        } else if let eventID {
            externalQuake = ExternalQuake(eventID: eventID, fromAlert: true)
        }
    }
}
