import CoreLocation
import MapKit

/// One location fix when the person asks for it ("Use my location"), with When In Use permission only.
/// Never runs in the background.
@MainActor
final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    static let shared = OneShotLocation()

    private let manager = CLLocationManager()
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private var fixContinuation: CheckedContinuation<CLLocation?, Never>?

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var authorization: CLAuthorizationStatus { manager.authorizationStatus }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    /// The last fix iOS already has, without asking for permission or a new fix. Nil when not authorized.
    var cachedLocation: CLLocation? { isAuthorized ? manager.location : nil }

    /// Asks for When In Use permission if needed, then returns one fix, or nil when denied or unavailable.
    func requestLocation() async -> CLLocation? {
        if authorization == .notDetermined {
            _ = await withCheckedContinuation { continuation in
                authContinuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        guard isAuthorized else { return nil }
        return await withCheckedContinuation { continuation in
            fixContinuation?.resume(returning: nil)
            fixContinuation = continuation
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard status != .notDetermined else { return }
            authContinuation?.resume(returning: status)
            authContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in
            fixContinuation?.resume(returning: location)
            fixContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            fixContinuation?.resume(returning: nil)
            fixContinuation = nil
        }
    }
}

/// Place names and place search through MapKit.
enum Places {
    /// A short name for a coordinate ("Phoenix, AZ"), or nil when MapKit has none.
    static func name(latitude: Double, longitude: Double) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)),
              let item = try? await request.mapItems.first else { return nil }
        return item.addressRepresentations?.cityWithContext ?? item.name
    }

    /// A place for a coordinate, named by reverse geocoding when MapKit has a name, else by its coordinates.
    static func place(latitude: Double, longitude: Double) async -> AlertPlace {
        let name = await name(latitude: latitude, longitude: longitude)
            ?? QuakeFormat.coordinates(latitude: latitude, longitude: longitude)
        return AlertPlace(name: name, latitude: latitude, longitude: longitude)
    }

    /// Places matching a search string, for choosing an alert place or a search center.
    static func search(_ text: String) async -> [AlertPlace] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.address, .pointOfInterest]
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.map { item in
            let coordinate = item.location.coordinate
            let name = item.addressRepresentations?.cityWithContext ?? item.name ?? text
            return AlertPlace(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)
        }
    }
}
