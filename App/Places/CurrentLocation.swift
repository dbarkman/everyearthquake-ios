import CoreLocation
import SwiftUI
import UIKit

/// Why a one-time location fix found no place.
enum LocationProblem: Equatable, Sendable {
    /// The person (or a device profile) turned location off for the app.
    case denied
    /// Location is allowed but no fix arrived.
    case unavailable

    /// Denied or restricted reads as off; anything else as unavailable.
    init(status: CLAuthorizationStatus) {
        self = status == .denied || status == .restricted ? .denied : .unavailable
    }

    /// What happened and what the person can do instead.
    var message: String {
        switch self {
        case .denied:
            String(localized: "Location is off for Every Earthquake. Allow it in Settings, search for a place, or enter coordinates.")
        case .unavailable:
            String(localized: "Your location isn't available right now. Search for a place or enter coordinates instead.")
        }
    }
}

/// One location fix on request, named by reverse geocoding. Shared by Search and the alert place picker.
@MainActor
enum CurrentLocation {
    enum Outcome: Equatable, Sendable {
        case found(AlertPlace)
        case failed(LocationProblem)
    }

    /// The row title in every place list.
    static var title: String { String(localized: "Current Location") }

    /// Reads the location once (asking for permission the first time) and names it. Nil when the task was
    /// cancelled, so a late fix never replaces a choice made since.
    static func find() async -> Outcome? {
        let fix = await OneShotLocation.shared.requestLocation()
        guard !Task.isCancelled else { return nil }
        guard let location = fix else {
            return .failed(LocationProblem(status: OneShotLocation.shared.authorization))
        }
        let place = await Places.place(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        guard !Task.isCancelled else { return nil }
        return .found(place)
    }
}

/// The Current Location row for a List: the caller's label, a spinner while the fix is on its way, and, when it
/// fails, what went wrong with an Open Settings button when location is off. Two rows when there is a problem.
struct CurrentLocationRow<Title: View>: View {
    let locating: Bool
    let problem: LocationProblem?
    /// The VoiceOver hint for the button: what choosing the location does on this screen.
    let hint: String
    let action: () -> Void
    @ViewBuilder let title: Title

    @Environment(\.openURL) private var openURL

    var body: some View {
        Button(action: action) {
            HStack {
                title
                Spacer()
                if locating {
                    ProgressView()
                        .tint(Palette.ink2)
                        .accessibilityLabel("Finding your location")
                }
            }
        }
        .disabled(locating)
        .accessibilityHint(Text(hint))
        if let problem {
            VStack(alignment: .leading, spacing: 8) {
                Text(problem.message)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if problem == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(url) }
                        .foregroundStyle(Palette.signal)
                }
            }
        }
    }
}
