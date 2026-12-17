import Foundation
import UserNotifications

/// The Alerts tab's pure rules: picker labels, radius presets, the severity strip and the status lines.
enum AlertsLogic {
    // MARK: - Status lines

    /// One line of the health checklist or the test result: a mark, a title and an optional detail.
    struct StatusLine: Equatable, Identifiable {
        enum Mark: Equatable {
            case ok, problem, checking, unknown

            /// The SF Symbol for the mark; nil for `checking`, which shows a spinner.
            var symbol: String? {
                switch self {
                case .ok: "checkmark.circle.fill"
                case .problem: "xmark.circle.fill"
                case .checking: nil
                case .unknown: "minus.circle"
                }
            }
        }

        enum Action: Equatable {
            case openNotificationSettings
        }

        let id: String
        let mark: Mark
        let title: String
        var detail: String?
        var action: Action?
    }

    /// The three health checks: notification permission, the server registration and delivery.
    static func healthLines(
        health: AlertsStore.Health,
        authorization: UNAuthorizationStatus,
        checking: Bool,
        enabled: Bool,
        now: Date = .now,
        locale: Locale = .current
    ) -> [StatusLine] {
        [
            notificationsLine(allowed: health.notificationsAllowed, authorization: authorization),
            registrationLine(health: health, checking: checking, enabled: enabled, now: now, locale: locale),
            deliveryLine(deliveringOK: health.deliveringOK, checking: checking),
        ]
    }

    private static func notificationsLine(allowed: Bool, authorization: UNAuthorizationStatus) -> StatusLine {
        if allowed {
            return StatusLine(id: "notifications", mark: .ok, title: String(localized: "Notifications allowed"))
        }
        if authorization == .notDetermined {
            return StatusLine(
                id: "notifications", mark: .unknown,
                title: String(localized: "Notifications not allowed yet"),
                detail: String(localized: "Turning on Earthquake alerts asks for permission.")
            )
        }
        return StatusLine(
            id: "notifications", mark: .problem,
            title: String(localized: "Notifications not allowed"),
            detail: String(localized: "Allow notifications for Every Earthquake in Settings."),
            action: .openNotificationSettings
        )
    }

    private static func registrationLine(health: AlertsStore.Health, checking: Bool, enabled: Bool, now: Date, locale: Locale) -> StatusLine {
        switch health.registered {
        case true?:
            return StatusLine(
                id: "registration", mark: .ok,
                title: String(localized: "Registered with Every Earthquake"),
                detail: health.lastUpdated.map { String(localized: "Checked \(QuakeFormat.ago($0, now: now, locale: locale))") }
            )
        case false?:
            return StatusLine(
                id: "registration", mark: enabled ? .problem : .unknown,
                title: String(localized: "Not registered yet"),
                detail: enabled ? nil : String(localized: "Turn on Earthquake alerts to register.")
            )
        case nil:
            return checking
                ? StatusLine(id: "registration", mark: .checking, title: String(localized: "Checking registration…"))
                : StatusLine(
                    id: "registration", mark: .unknown,
                    title: String(localized: "Registration not checked yet"),
                    detail: String(localized: "Pull down to check again.")
                )
        }
    }

    private static func deliveryLine(deliveringOK: Bool?, checking: Bool) -> StatusLine {
        switch deliveringOK {
        case true?:
            return StatusLine(id: "delivery", mark: .ok, title: String(localized: "Alerts delivering"))
        case false?:
            return StatusLine(
                id: "delivery", mark: .problem,
                title: String(localized: "Alerts not delivering"),
                detail: String(localized: "Apple refused the last alert. Send a test to check.")
            )
        case nil:
            return checking
                ? StatusLine(id: "delivery", mark: .checking, title: String(localized: "Checking delivery…"))
                : StatusLine(id: "delivery", mark: .unknown, title: String(localized: "Delivery not checked yet"))
        }
    }

    /// The server or network error the store last saw.
    static func errorLine(_ message: String) -> StatusLine {
        StatusLine(id: "error", mark: .problem, title: String(localized: "Couldn't reach Every Earthquake"), detail: message)
    }

    /// What the test button's status line says, or nil when there is nothing to say.
    static func testLine(state: AlertsStore.TestState, enabled: Bool, allowed: Bool) -> StatusLine? {
        switch state {
        case .sending:
            return StatusLine(id: "test", mark: .checking, title: String(localized: "Sending…"))
        case .sent:
            return StatusLine(id: "test", mark: .ok, title: String(localized: "Sent. It should arrive in a few seconds."))
        case .failed(let message):
            return StatusLine(id: "test", mark: .problem, title: String(localized: "The test didn't send."), detail: message)
        case .idle:
            if !enabled {
                return StatusLine(id: "test", mark: .unknown, title: String(localized: "Turn on Earthquake alerts to send a test."))
            }
            if !allowed {
                return StatusLine(id: "test", mark: .unknown, title: String(localized: "Allow notifications to send a test."))
            }
            return nil
        }
    }

    /// The test button works only with alerts on, notifications allowed and no test already sending.
    static func canSendTest(state: AlertsStore.TestState, enabled: Bool, allowed: Bool) -> Bool {
        enabled && allowed && state != .sending
    }

    // MARK: - Magnitude

    /// "All quakes" for 0, else "M3.0 and stronger".
    static func magnitudeLabel(_ magnitude: Double, locale: Locale = .current) -> String {
        magnitude == 0
            ? String(localized: "All quakes")
            : String(localized: "\(QuakeFormat.magnitudeLabel(magnitude, locale: locale)) and stronger")
    }

    /// True when some quakes in the band reach the threshold. Micro spans 0 to 2.9, so thresholds 0 to 2
    /// include it; Major has no upper end, so every threshold includes it.
    static func includes(_ band: Band, threshold: Double) -> Bool {
        guard let next = Band(rawValue: band.rawValue + 1) else { return true }
        return threshold < next.lowerBound
    }

    /// The alert threshold a tap on a band sets: that band and every stronger one.
    static func threshold(tapping band: Band) -> Double {
        band.lowerBound
    }

    /// The strip's compact range: "0–2.9", "3–3.9", …, "7+".
    static func stripRange(_ band: Band, locale: Locale = .current) -> String {
        let lower = band.lowerBound.formatted(.number.precision(.fractionLength(0)).locale(locale))
        guard let next = Band(rawValue: band.rawValue + 1) else { return "\(lower)+" }
        return "\(lower)–\(QuakeFormat.magnitude(next.lowerBound - 0.1, locale: locale))"
    }

    /// One sentence for VoiceOver: which bands the threshold includes and which are off.
    static func stripAccessibilityLabel(threshold: Double) -> String {
        let included = Band.allCases.filter { includes($0, threshold: threshold) }.map(\.word)
        let off = Band.allCases.filter { !includes($0, threshold: threshold) }.map(\.word)
        let includedText = String(localized: "Alerts include \(included.joined(separator: ", ")).")
        guard !off.isEmpty else { return includedText }
        return includedText + " " + String(localized: "Off: \(off.joined(separator: ", ")).")
    }

    // MARK: - Place and radius

    /// The radius choices, the same numbers in miles or kilometers.
    static let radiusPresets: [Double] = [25, 50, 100, 250, 500, 1000, 2500]

    /// The presets, plus the current radius when an earlier version saved one that isn't a preset.
    static func radiusChoices(including current: Double) -> [Double] {
        radiusPresets.contains(current) ? radiusPresets : (radiusPresets + [current]).sorted()
    }

    /// The preset nearest to the same distance in the new units (250 miles → 500 kilometers).
    static func convertRadius(_ radius: Double, from old: DistanceUnit, to new: DistanceUnit) -> Double {
        guard old != new else { return radius }
        let converted = new.fromKilometers(old.toKilometers(radius))
        return radiusPresets.min { abs($0 - converted) < abs($1 - converted) } ?? converted
    }

    /// "1,000 miles".
    static func radiusLabel(_ radius: Double, units: DistanceUnit, locale: Locale = .current) -> String {
        let number = radius.formatted(.number.precision(.fractionLength(0)).locale(locale))
        return String(localized: "\(number) \(units.longName)")
    }

    /// "Miles" / "Kilometers" for the units control.
    static func unitTitle(_ unit: DistanceUnit) -> String {
        unit == .miles ? String(localized: "Miles") : String(localized: "Kilometers")
    }
}
