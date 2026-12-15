import Observation
import UIKit
import UserNotifications
import WidgetKit

/// Owns alert settings, notification permission, APNs registration and the server's view of this device.
///
/// The push permission prompt appears only from `setEnabled(true)`, never at launch.
@MainActor
@Observable
final class AlertsStore {
    static let shared = AlertsStore()

    /// The three health checks on the Alerts tab.
    struct Health: Equatable {
        /// iOS lets the app show alerts.
        var notificationsAllowed: Bool
        /// The server holds this device with alerts on (nil while checking or offline).
        var registered: Bool?
        /// Apple accepted the most recent alert (nil until the server answers).
        var deliveringOK: Bool?
        /// When the server last saved this device's settings (UTC from the server).
        var lastUpdated: Date?
    }

    enum TestState: Equatable {
        case idle, sending, sent, failed(String)
    }

    private(set) var prefs: AlertPrefs
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var serverRecord: TokenRecord?
    private(set) var checkingServer = false
    private(set) var lastError: String?
    var testState: TestState = .idle

    private(set) var token: String?
    private var uuid: String?
    private let defaults: UserDefaults
    private let api: APIClient

    private static let prefsKey = "alertPrefs.v13"

    init(defaults: UserDefaults = .standard, api: APIClient = .shared) {
        self.defaults = defaults
        self.api = api
        if let data = defaults.data(forKey: Self.prefsKey), let saved = try? JSONDecoder().decode(AlertPrefs.self, from: data) {
            prefs = saved
        } else if let migrated = LegacySettings.migrate(from: defaults) {
            prefs = migrated
        } else {
            prefs = AlertPrefs()
        }
        token = defaults.string(forKey: LegacySettings.Key.apnsToken)
        uuid = defaults.string(forKey: LegacySettings.Key.uuid)
        persist()
    }

    var notificationsAllowed: Bool {
        authorization == .authorized || authorization == .provisional || authorization == .ephemeral
    }

    var health: Health {
        Health(
            notificationsAllowed: notificationsAllowed,
            registered: serverRecord.map { $0.sendPush == 1 } ?? (checkingServer ? nil : (token == nil ? false : nil)),
            deliveringOK: serverRecord.map { ($0.consecutiveErrors ?? 0) == 0 },
            lastUpdated: serverRecord?.updated.flatMap(Self.parseServerDate)
        )
    }

    /// "You'll get an alert for every quake of M4.0 or stronger within 250 miles of Phoenix, AZ."
    var summarySentence: String {
        let magnitude = prefs.minMagnitude == 0
            ? String(localized: "every quake USGS reports")
            : String(localized: "every quake of M\(QuakeFormat.magnitude(prefs.minMagnitude)) or stronger")
        guard prefs.enabled else { return String(localized: "Alerts are off. Turn them on to hear about \(magnitude).") }
        if prefs.limitToPlace, let place = prefs.place {
            let radius = prefs.radius.formatted(.number.precision(.fractionLength(0)))
            return String(localized: "You'll get an alert for \(magnitude) within \(radius) \(prefs.units.longName) of \(place.name).")
        }
        return String(localized: "You'll get an alert for \(magnitude), anywhere in the world.")
    }

    // MARK: - Lifecycle

    /// At launch and on every return to the foreground: re-read permission, and re-register with APNs when
    /// already allowed (no prompt). Then check the server.
    func refresh() async {
        authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if notificationsAllowed {
            UIApplication.shared.registerForRemoteNotifications()
        }
        await refreshServer()
    }

    /// Turning alerts on asks for permission the first time. Returns false when the person declined.
    @discardableResult
    func setEnabled(_ on: Bool) async -> Bool {
        if on {
            if authorization == .notDetermined {
                let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
                authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                if !granted { return false }
            }
            guard notificationsAllowed else { return false }
            UIApplication.shared.registerForRemoteNotifications()
        }
        var next = prefs
        next.enabled = on
        await update(next)
        return true
    }

    /// Saves new settings locally, shares the magnitude with the widget and sends them to the server.
    func update(_ next: AlertPrefs) async {
        prefs = next
        persist()
        await sync()
    }

    /// Called by the app delegate with the APNs token.
    func didRegister(deviceToken: Data) async {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        let changed = hex != token
        token = hex
        defaults.set(hex, forKey: LegacySettings.Key.apnsToken)
        if changed || serverRecord == nil {
            await sync()
        }
    }

    func sendTest() async {
        guard let token else {
            testState = .failed(String(localized: "This device hasn't registered for alerts yet."))
            return
        }
        testState = .sending
        do {
            switch try await api.sendTestPush(token: token) {
            case .sent:
                testState = .sent
            case .notRegistered, .tokenRejected:
                await sync()
                testState = .failed(String(localized: "This device had to register again. Try the test once more."))
            case .apnsError(let message):
                testState = .failed(message)
            }
        } catch {
            testState = .failed(error.localizedDescription)
        }
        await refreshServer()
    }

    // MARK: - Server

    private func sync() async {
        guard let token else { return }
        do {
            if let newUUID = try await api.register(prefs.registration(token: token, uuid: uuid, debug: Self.debugFlag)) {
                uuid = newUUID
                defaults.set(newUUID, forKey: LegacySettings.Key.uuid)
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        await refreshServer()
    }

    private func refreshServer() async {
        guard let token else { return }
        checkingServer = true
        defer { checkingServer = false }
        do {
            serverRecord = try await api.lookup(token: token)
            lastError = nil
            if serverRecord == nil, prefs.enabled {
                // The server lost or pruned this device: register again with the saved settings.
                if let newUUID = try await api.register(prefs.registration(token: token, uuid: uuid, debug: Self.debugFlag)) {
                    uuid = newUUID
                    defaults.set(newUUID, forKey: LegacySettings.Key.uuid)
                }
                serverRecord = try await api.lookup(token: token)
            }
            await adoptServerPlaceIfPending()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// 1.2's "use my location" alerts had no saved coordinates on the device; the server has the last ones.
    private func adoptServerPlaceIfPending() async {
        guard prefs.placeFromServerPending, let record = serverRecord,
              let lat = record.latitude, let lon = record.longitude else { return }
        let name = await Places.name(latitude: lat, longitude: lon) ?? String(localized: "Saved place")
        prefs.place = AlertPlace(name: name, latitude: lat, longitude: lon)
        prefs.placeFromServerPending = false
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(prefs) {
            defaults.set(data, forKey: Self.prefsKey)
        }
        SharedSettings.alertMagnitude = prefs.minMagnitude
        SharedSettings.units = prefs.units
        WidgetCenter.shared.reloadTimelines(ofKind: SharedSettings.widgetKind)
    }

    private static var debugFlag: Int {
        #if DEBUG
        1
        #else
        0
        #endif
    }

    private static func parseServerDate(_ text: String) -> Date? {
        var style = Date.ISO8601FormatStyle(timeZone: .gmt)
        style = style.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).dateSeparator(.dash)
        return try? style.parse(text + "Z")
    }
}
