import Foundation
import Testing
import UserNotifications
@testable import EveryEarthquake

@Suite struct AlertsStripTests {
    @Test(arguments: [
        (0.0, [Band.micro, .minor, .light, .moderate, .strong, .major]),
        (2.0, [.micro, .minor, .light, .moderate, .strong, .major]),
        (3.0, [.minor, .light, .moderate, .strong, .major]),
        (5.0, [.moderate, .strong, .major]),
        (7.0, [.major]),
        (9.0, [.major]),
    ] as [(Double, [Band])])
    func inclusion(threshold: Double, expected: [Band]) {
        let included = Band.allCases.filter { AlertsLogic.includes($0, threshold: threshold) }
        #expect(included == expected)
    }

    @Test func tappingABandIncludesItAndEveryStrongerOne() {
        for band in Band.allCases {
            let threshold = AlertsLogic.threshold(tapping: band)
            let included = Band.allCases.filter { AlertsLogic.includes($0, threshold: threshold) }
            #expect(included == Band.allCases.filter { $0 >= band })
            #expect(AlertPrefs.magnitudeChoices.contains(threshold))
        }
    }

    @Test func ranges() {
        let en = Locale(identifier: "en_US")
        #expect(AlertsLogic.stripRange(.micro, locale: en) == "0–2.9")
        #expect(AlertsLogic.stripRange(.minor, locale: en) == "3–3.9")
        #expect(AlertsLogic.stripRange(.strong, locale: en) == "6–6.9")
        #expect(AlertsLogic.stripRange(.major, locale: en) == "7+")
    }

    @Test func accessibilityLabelNamesIncludedAndOffBands() {
        let label = AlertsLogic.stripAccessibilityLabel(threshold: 5)
        #expect(label.contains("Moderate, Strong, Major"))
        #expect(label.contains("Off: Micro, Minor, Light"))
        #expect(!AlertsLogic.stripAccessibilityLabel(threshold: 0).contains("Off"))
    }
}

@Suite struct AlertsLabelTests {
    @Test func magnitudeLabels() {
        let en = Locale(identifier: "en_US")
        #expect(AlertsLogic.magnitudeLabel(0, locale: en) == "All quakes")
        #expect(AlertsLogic.magnitudeLabel(3, locale: en) == "M3.0 and stronger")
        #expect(AlertsLogic.magnitudeLabel(9, locale: en) == "M9.0 and stronger")
    }

    @Test func radiusLabelsGroupThousands() {
        let en = Locale(identifier: "en_US")
        #expect(AlertsLogic.radiusLabel(1000, units: .miles, locale: en) == "1,000 miles")
        #expect(AlertsLogic.radiusLabel(25, units: .kilometers, locale: en) == "25 kilometers")
    }
}

@Suite struct AlertsRadiusTests {
    @Test func presetsAreTheSameInBothUnits() {
        #expect(AlertsLogic.radiusChoices(including: 250) == [25, 50, 100, 250, 500, 1000, 2500])
    }

    @Test func legacyRadiusJoinsTheChoices() {
        #expect(AlertsLogic.radiusChoices(including: 300) == [25, 50, 100, 250, 300, 500, 1000, 2500])
    }

    @Test func switchingUnitsKeepsRoughlyTheSameDistance() {
        #expect(AlertsLogic.convertRadius(250, from: .miles, to: .kilometers) == 500)
        #expect(AlertsLogic.convertRadius(100, from: .kilometers, to: .miles) == 50)
        #expect(AlertsLogic.convertRadius(1000, from: .kilometers, to: .miles) == 500)
        #expect(AlertsLogic.convertRadius(300, from: .miles, to: .miles) == 300)
    }
}

@Suite struct AlertsHealthTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func lines(_ health: AlertsStore.Health, authorization: UNAuthorizationStatus = .authorized,
                       checking: Bool = false, enabled: Bool = true) -> [AlertsLogic.StatusLine] {
        AlertsLogic.healthLines(health: health, authorization: authorization, checking: checking, enabled: enabled,
                                now: now, locale: Locale(identifier: "en_US"))
    }

    @Test func allGood() {
        let health = AlertsStore.Health(notificationsAllowed: true, registered: true, deliveringOK: true,
                                        lastUpdated: now.addingTimeInterval(-300))
        let result = lines(health)
        #expect(result.map(\.mark) == [.ok, .ok, .ok])
        #expect(result[0].title == "Notifications allowed")
        #expect(result[1].detail?.hasPrefix("Checked 5") == true)
        #expect(result[2].title == "Alerts delivering")
    }

    @Test func deniedOffersSettings() {
        let health = AlertsStore.Health(notificationsAllowed: false, registered: nil, deliveringOK: nil, lastUpdated: nil)
        let result = lines(health, authorization: .denied)
        #expect(result[0].mark == .problem)
        #expect(result[0].action == .openNotificationSettings)
    }

    @Test func neverAskedHasNoSettingsButton() {
        let health = AlertsStore.Health(notificationsAllowed: false, registered: false, deliveringOK: nil, lastUpdated: nil)
        let result = lines(health, authorization: .notDetermined, enabled: false)
        #expect(result[0].mark == .unknown)
        #expect(result[0].action == nil)
        #expect(result[1].title == "Not registered yet")
        #expect(result[1].mark == .unknown)
    }

    @Test func checkingShowsSpinners() {
        let health = AlertsStore.Health(notificationsAllowed: true, registered: nil, deliveringOK: nil, lastUpdated: nil)
        let result = lines(health, checking: true)
        #expect(result[1].mark == .checking)
        #expect(result[2].mark == .checking)
    }

    @Test func refusedDeliveryExplains() {
        let health = AlertsStore.Health(notificationsAllowed: true, registered: true, deliveringOK: false, lastUpdated: nil)
        let result = lines(health)
        #expect(result[2].mark == .problem)
        #expect(result[2].detail == "Apple refused the last alert. Send a test to check.")
    }
}

@Suite struct AlertsTestButtonTests {
    @Test func buttonNeedsAlertsOnAndAllowed() {
        #expect(AlertsLogic.canSendTest(state: .idle, enabled: true, allowed: true))
        #expect(!AlertsLogic.canSendTest(state: .idle, enabled: false, allowed: true))
        #expect(!AlertsLogic.canSendTest(state: .idle, enabled: true, allowed: false))
        #expect(!AlertsLogic.canSendTest(state: .sending, enabled: true, allowed: true))
    }

    @Test func statusLines() {
        #expect(AlertsLogic.testLine(state: .idle, enabled: true, allowed: true) == nil)
        #expect(AlertsLogic.testLine(state: .sent, enabled: true, allowed: true)?.title == "Sent. It should arrive in a few seconds.")
        #expect(AlertsLogic.testLine(state: .sending, enabled: true, allowed: true)?.mark == .checking)
        let failed = AlertsLogic.testLine(state: .failed("Bad token"), enabled: true, allowed: true)
        #expect(failed?.mark == .problem)
        #expect(failed?.detail == "Bad token")
        #expect(AlertsLogic.testLine(state: .idle, enabled: false, allowed: true)?.mark == .unknown)
    }
}

@MainActor
private final class FakeAlertsStore: AlertPrefsSaving {
    var prefs = AlertPrefs()
    var saves: [AlertPrefs] = []

    func update(_ next: AlertPrefs) async {
        prefs = next
        saves.append(next)
    }
}

@MainActor
@Suite struct AlertsEditorTests {
    @Test func editsCoalesceIntoOneSave() async {
        let store = FakeAlertsStore()
        let editor = AlertsEditor(delay: .seconds(60))
        editor.edit({ $0.radius = 500 }, saveTo: store)
        editor.edit({ $0.units = .kilometers }, saveTo: store)
        #expect(editor.draft.radius == 500)
        #expect(store.saves.isEmpty)
        await editor.flush(to: store)
        #expect(store.saves.count == 1)
        let saved = store.prefs
        #expect(saved.radius == 500)
        #expect(saved.units == .kilometers)
    }

    @Test func saveKeepsStoreChangesMadeMeanwhile() async {
        let store = FakeAlertsStore()
        let editor = AlertsEditor(delay: .seconds(60))
        editor.edit({ $0.minMagnitude = 3 }, saveTo: store)
        store.prefs.enabled = true
        await editor.flush(to: store)
        let saved = store.prefs
        #expect(saved.enabled)
        #expect(saved.minMagnitude == 3)
    }

    @Test func adoptWaitsForPendingEdits() async {
        let store = FakeAlertsStore()
        let editor = AlertsEditor(delay: .seconds(60))
        editor.edit({ $0.minMagnitude = 2 }, saveTo: store)
        var other = AlertPrefs()
        other.minMagnitude = 7
        editor.adopt(other)
        #expect(editor.draft.minMagnitude == 2)
        await editor.flush(to: store)
        editor.adopt(other)
        #expect(editor.draft.minMagnitude == 7)
    }

    @Test func pauseSavesOnItsOwn() async throws {
        let store = FakeAlertsStore()
        let editor = AlertsEditor(delay: .milliseconds(20))
        editor.edit({ $0.limitToPlace = true }, saveTo: store)
        editor.edit({ $0.radius = 50 }, saveTo: store)
        try await Task.sleep(for: .milliseconds(500))
        #expect(store.saves.count == 1)
        let saved = store.prefs
        #expect(saved.limitToPlace)
        #expect(saved.radius == 50)
    }
}
