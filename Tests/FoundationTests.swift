import Foundation
import Testing
@testable import EveryEarthquake

@Suite struct QuakeDecodingTests {
    @Test func samplesDecode() {
        #expect(SampleQuakes.all.count == 13)
        #expect(SampleQuakes.felt.felt == 29146)
        #expect(SampleQuakes.felt.hasTsunamiFlag)
    }

    @Test func legacyStringShapeDecodesToo() throws {
        let json = #"[{"id":"ci1","magnitude":"1.57","time":"1797295698250","depth":"9.4","latitude":"33.2","longitude":"-116.7","felt":"","tsunami":"0","place":"6 km N of X, CA","timezone":""}]"#
        let quake = try #require(try JSONDecoder().decode([Quake].self, from: Data(json.utf8)).first)
        #expect(quake.magnitude == 1.57)
        #expect(quake.time == 1_797_295_698_250)
        #expect(quake.felt == nil)
        #expect(quake.isApproximateTimeZone)
    }

    @Test func zoneFallsBackToLongitude() {
        let quake = Quake(id: "x", magnitude: 3, time: 0, latitude: 0, longitude: -116.7)
        #expect(quake.epicenterTimeZone.secondsFromGMT() == -8 * 3600)
        #expect(quake.isApproximateTimeZone)
    }

    @Test func bdcLineSkipsEmptyAndRepeats() {
        let quake = Quake(id: "x", magnitude: 3, time: 0, latitude: 0, longitude: 0,
                          country: "Japan", subnational: "Tokyo", city: "Tokyo")
        #expect(quake.bdcLine == "Tokyo, Japan")
        #expect(Quake(id: "y", magnitude: 3, time: 0, latitude: 0, longitude: 0, country: "").bdcLine == nil)
    }
}

@Suite struct BandTests {
    @Test(arguments: [(nil, Band.micro), (2.99, .micro), (3.0, .minor), (4.95, .light), (5.0, .moderate), (6.9, .strong), (7.0, .major), (9.1, .major)] as [(Double?, Band)])
    func bands(magnitude: Double?, band: Band) {
        #expect(Band(magnitude: magnitude) == band)
    }
}

@Suite struct FormatTests {
    let en = Locale(identifier: "en_US")

    @Test func magnitudeAlwaysHasOneDecimal() {
        #expect(QuakeFormat.magnitude(3, locale: en) == "3.0")
        #expect(QuakeFormat.magnitude(4.56, locale: en) == "4.6")
        #expect(QuakeFormat.magnitude(nil, locale: en) == "–")
    }

    @Test func offsets() {
        let date = Date(timeIntervalSince1970: 1_797_295_698)
        #expect(QuakeFormat.utcOffset(TimeZone(identifier: "America/Los_Angeles")!, at: date) == "UTC−8")
        #expect(QuakeFormat.utcOffset(TimeZone(identifier: "Asia/Kolkata")!, at: date) == "UTC+5:30")
        #expect(QuakeFormat.utcOffset(.gmt, at: date) == "UTC")
    }

    @Test func epicenterTimeUsesTheQuakesZoneAndGregorianDates() {
        // 2026-12-15 00:48:18 UTC = Mon Dec 14, 4:48 PM in Los Angeles.
        let quake = SampleQuakes.small
        let text = QuakeFormat.epicenterTime(quake, locale: en)
        #expect(text.hasPrefix("Mon 4:48"))
        #expect(text.hasSuffix("· UTC−8"))
        let buddhist = Locale(identifier: "th_TH@calendar=buddhist")
        #expect(!QuakeFormat.fullTime(quake.date, zone: .gmt, locale: buddhist).contains("2569"))
    }

    @Test func roman() {
        #expect(QuakeFormat.roman(4.4) == "IV")
        #expect(QuakeFormat.roman(0.2) == nil)
        #expect(QuakeFormat.roman(12) == "XII")
    }
}

@Suite struct MergerTests {
    func quake(_ id: String, t: Int64, lat: Double, lon: Double, mag: Double, sources: String = ",us,", ids: String? = nil) -> Quake {
        Quake(id: id, magnitude: mag, time: t, ids: ids, sources: sources, latitude: lat, longitude: lon)
    }

    @Test func foldsCloseReportsAndKeepsTheBestSourced() {
        let a = quake("ak1", t: 1_000_000, lat: 61.0, lon: -150.0, mag: 4.1, sources: ",ak,")
        let b = quake("us1", t: 1_012_000, lat: 61.1, lon: -150.1, mag: 4.3, sources: ",ak,us,")
        let c = quake("ci9", t: 5_000_000, lat: 34.0, lon: -118.0, mag: 2.0)
        let merged = DuplicateMerger.merge([a, c, b])
        #expect(merged.count == 2)
        #expect(merged[0].primary.id == "us1")
        #expect(merged[0].duplicates.map(\.id) == ["ak1"])
        #expect(merged[1].primary.id == "ci9")
    }

    @Test func keepsDistinctQuakesApart() {
        let base = quake("a", t: 0, lat: 0, lon: 0, mag: 4)
        #expect(DuplicateMerger.merge([base, quake("b", t: 31_000, lat: 0, lon: 0, mag: 4)]).count == 2)
        #expect(DuplicateMerger.merge([base, quake("c", t: 0, lat: 0.6, lon: 0, mag: 4)]).count == 2)
        #expect(DuplicateMerger.merge([base, quake("d", t: 0, lat: 0, lon: 0, mag: 5.5)]).count == 2)
    }

    @Test func usgsAssociationAlwaysMerges() {
        let a = quake("ak1", t: 0, lat: 0, lon: 0, mag: 4)
        let b = quake("us1", t: 600_000, lat: 5, lon: 5, mag: 4, ids: ",us1,ak1,")
        #expect(DuplicateMerger.merge([a, b]).count == 1)
    }
}

@Suite struct MigrationTests {
    func defaults(_ values: [String: Any]) -> UserDefaults {
        let suite = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        for (key, value) in values { defaults.set(value, forKey: key) }
        return defaults
    }

    @Test func freshInstallHasNothingToMigrate() {
        #expect(LegacySettings.migrate(from: defaults([:])) == nil)
    }

    @Test func manualPlaceCarriesOver() throws {
        let prefs = try #require(LegacySettings.migrate(from: defaults([
            "sendPush": true, "notificationMagnitude": "M 3 and greater\rabout 50 per day",
            "sendPushForLocation": true, "automaticLocationNotifications": false,
            "manualLocationDataNotifications": "33.45,-112.07", "radiusSelectedNotifications": "150",
            "unitsSelectedNotifications": "kilometers",
        ])))
        #expect(prefs.enabled)
        #expect(prefs.minMagnitude == 3)
        #expect(prefs.place == AlertPlace(name: "Saved place", latitude: 33.45, longitude: -112.07))
        #expect(prefs.radius == 150)
        #expect(prefs.units == .kilometers)
        #expect(!prefs.placeFromServerPending)
    }

    @Test func gpsPlaceWaitsForTheServer() throws {
        let prefs = try #require(LegacySettings.migrate(from: defaults([
            "sendPush": true, "notificationMagnitude": "All Magnitudes\rabout 350 per day",
            "sendPushForLocation": true, "automaticLocationNotifications": true,
        ])))
        #expect(prefs.minMagnitude == 0)
        #expect(prefs.place == nil)
        #expect(prefs.placeFromServerPending)
    }

    @Test func oldSaveWithMissingKeysStillLoads() throws {
        let prefs = try JSONDecoder().decode(AlertPrefs.self, from: Data(#"{"enabled":true}"#.utf8))
        #expect(prefs.enabled)
        #expect(prefs.minMagnitude == 5)
    }

    @Test func registrationSendsThePlaceOnlyWhenUsed() {
        var prefs = AlertPrefs()
        prefs.enabled = true
        prefs.limitToPlace = true
        prefs.place = AlertPlace(name: "P", latitude: 1, longitude: 2)
        let on = prefs.registration(token: "t", uuid: "u", debug: 0)
        #expect(on.location == 1 && on.latitude == 1 && on.units != nil)
        prefs.limitToPlace = false
        let off = prefs.registration(token: "t", uuid: "u", debug: 0)
        #expect(off.location == 0 && off.latitude == nil && off.radius == nil)
    }
}

@Suite struct ReviewPromptTests {
    func prompt(_ defaults: UserDefaults, version: String = "1.3") -> ReviewPrompt {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return ReviewPrompt(defaults: defaults, appVersion: version, calendar: cal)
    }

    @Test func asksOnTheFifthDistinctDayOncePerVersion() {
        let defaults = UserDefaults(suiteName: "review.\(UUID().uuidString)")!
        let p = prompt(defaults)
        let day: TimeInterval = 86_400
        for i in 0..<4 {
            p.appOpened(at: Date(timeIntervalSince1970: Double(i) * day))
            p.appOpened(at: Date(timeIntervalSince1970: Double(i) * day + 3600))
        }
        #expect(!p.shouldAskOnDetailExit(openedFromAlert: false))
        p.appOpened(at: Date(timeIntervalSince1970: 4 * day))
        #expect(p.shouldAskOnDetailExit(openedFromAlert: false))
        #expect(!p.shouldAskOnDetailExit(openedFromAlert: true))
        p.markAsked()
        #expect(!p.shouldAskOnDetailExit(openedFromAlert: false))
        #expect(prompt(defaults, version: "1.4").shouldAskOnDetailExit(openedFromAlert: false))
    }
}

@Suite struct DeepLinkTests {
    @Test func roundTrips() {
        #expect(DeepLink(url: DeepLink.quake(id: "us7000u61d").url) == .quake(id: "us7000u61d"))
        #expect(DeepLink(url: DeepLink.alerts.url) == .alerts)
        #expect(DeepLink(url: URL(string: "https://example.com/quake/x")!) == nil)
    }
}
