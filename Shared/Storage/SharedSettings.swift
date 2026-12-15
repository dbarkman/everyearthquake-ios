import Foundation

/// Settings the app shares with the widget through the app group. The app writes; the widget only reads.
enum SharedSettings {
    static let appGroup = "group.com.dbarkman.everyearthquake"
    /// The widget's kind string, for `WidgetCenter.reloadTimelines(ofKind:)`.
    static let widgetKind = "LatestQuakes"

    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    private enum Key {
        static let alertMagnitude = "shared.alertMagnitude"
        static let units = "shared.units"
    }

    /// The person's alert magnitude (the widget shows quakes at or above it). 4 until the app has written one.
    static var alertMagnitude: Double {
        get { defaults.object(forKey: Key.alertMagnitude) as? Double ?? 4 }
        set { defaults.set(newValue, forKey: Key.alertMagnitude) }
    }

    static var units: DistanceUnit {
        get { defaults.string(forKey: Key.units).flatMap(DistanceUnit.init(rawValue:)) ?? .localeDefault }
        set { defaults.set(newValue.rawValue, forKey: Key.units) }
    }
}

/// The app's URL scheme. The widget opens a quake with `everyearthquake://quake/<id>`.
enum DeepLink: Equatable, Sendable {
    case quake(id: String)
    case alerts

    static let scheme = "everyearthquake"

    var url: URL {
        switch self {
        case .quake(let id): URL(string: "\(Self.scheme)://quake/\(id)")!
        case .alerts: URL(string: "\(Self.scheme)://alerts")!
        }
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch url.host() {
        case "quake":
            let id = url.pathComponents.dropFirst().first ?? ""
            guard !id.isEmpty else { return nil }
            self = .quake(id: id)
        case "alerts":
            self = .alerts
        default:
            return nil
        }
    }
}
