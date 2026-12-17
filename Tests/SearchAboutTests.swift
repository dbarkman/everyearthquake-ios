import Foundation
import Testing
@testable import EveryEarthquake

@Suite struct SearchRequestTests {
    let en = Locale(identifier: "en_US")
    let phoenix = AlertPlace(name: "Phoenix, AZ", latitude: 33.45, longitude: -112.07)

    @Test func windowsMapToIntervals() {
        #expect(SearchWindow.presets.map(\.interval) == ["P7D", "P30D", "P365D", nil])
    }

    @Test func queryAsksForOneRadiusPageNewestFirst() {
        let request = SearchRequest(origin: .place(phoenix), radius: 250, window: .year, minMagnitude: 2.5, units: .kilometers)
        let items = Dictionary(uniqueKeysWithValues: request.query(start: 200).queryItems.map { ($0.name, $0.value ?? "") })
        #expect(items["interval"] == "P365D")
        #expect(items["magnitude"] == "2.5")
        #expect(items["orderBy"] == "time")
        #expect(items["count"] == "100")
        #expect(items["start"] == "200")
        #expect(items["latitude"] == "33.45")
        #expect(items["longitude"] == "-112.07")
        #expect(items["radius"] == "250.0")
        #expect(items["units"] == "kilometers")
    }

    @Test func allMagnitudesSendsNoMinimum() {
        let request = SearchRequest(origin: .place(phoenix))
        #expect(!request.query(start: 0).queryItems.contains { $0.name == "magnitude" })
    }

    @Test func summaryCountsAndScope() {
        let request = SearchRequest(origin: .place(phoenix), radius: 100, window: .month, minMagnitude: 0, units: .miles)
        #expect(request.summary(count: 23, hasMore: false, locale: en) == "23 quakes within 100 mi in the last month")
        #expect(request.summary(count: 1, hasMore: false, locale: en) == "1 quake within 100 mi in the last month")
        #expect(request.summary(count: 0, hasMore: false, locale: en) == "0 quakes within 100 mi in the last month")
        #expect(request.summary(count: 100, hasMore: true, locale: en) == "100+ quakes within 100 mi in the last month")
    }

    @Test func summaryNamesTheMinimumWithOneDecimal() {
        let request = SearchRequest(origin: .place(phoenix), radius: 50, window: .week, minMagnitude: 4, units: .kilometers)
        #expect(request.summary(count: 1234, hasMore: false, locale: en) == "1,234 quakes of M4.0 or stronger within 50 km in the last week")
        #expect(request.emptyText(locale: en) == "USGS recorded no quakes of M4.0 or stronger within 50 km in the last week. Try a wider radius, a longer time span, or a lower magnitude.")
    }

    @Test func magnitudeTitles() {
        #expect(SearchRequest.magnitudeTitle(0, locale: en) == "All magnitudes")
        #expect(SearchRequest.magnitudeTitle(4, locale: en) == "M4.0+")
        #expect(SearchRequest.magnitudeTitle(2.5, locale: en) == "M2.5+")
        #expect(SearchRequest.magnitudeTitle(9, locale: en) == "M9.0+")
    }

    @Test func magnitudeChoicesReachEveryWholeLevel() {
        let choices = SearchRequest.magnitudeChoices
        #expect(choices.first == 0)
        #expect(choices == choices.sorted())
        for level in 1...9 { #expect(choices.contains(Double(level))) }
    }
}

@Suite struct SearchResultsTests {
    private func page(_ range: Range<Int>) -> [Quake] {
        range.map { Quake(id: "q\($0)", magnitude: 2, time: Int64(10_000_000 - $0 * 60_000), latitude: Double($0), longitude: 0) }
    }

    @Test func fullPageMeansMore() {
        var results = SearchResults()
        results.append(page: page(0..<100))
        #expect(results.hasMore)
        #expect(results.nextStart == 100)
        #expect(results.quakes.count == 100)
    }

    @Test func shortPageEndsPagingAndRepeatsAreSkipped() {
        var results = SearchResults()
        results.append(page: page(0..<100))
        // A new quake arrived between pages, so the next page starts with the last one already held.
        results.append(page: page(99..<140))
        #expect(!results.hasMore)
        #expect(results.nextStart == 141)
        #expect(results.quakes.count == 140)
        #expect(Set(results.quakes.map(\.id)).count == 140)
    }

    @Test func emptyFirstPageHasNoMore() {
        var results = SearchResults()
        results.append(page: [])
        #expect(!results.hasMore)
        #expect(results.quakes.isEmpty)
    }

    @Test func mergeFoldsReportsOfOneQuake() async {
        let ci = Quake(id: "ci1", magnitude: 4.1, time: 1_000_000, sources: ",ci,us,", latitude: 34, longitude: -118)
        let us = Quake(id: "us1", magnitude: 4.0, time: 1_005_000, latitude: 34.05, longitude: -118.02)
        let other = Quake(id: "ci2", magnitude: 2.2, time: 900_000, latitude: 36, longitude: -120)
        let merged = await SearchResults.merged([ci, us, other])
        #expect(merged.map(\.id) == ["ci1", "ci2"])
        #expect(merged.first?.duplicates.map(\.id) == ["us1"])
    }
}

@Suite struct RecentSearchesTests {
    let phoenix = AlertPlace(name: "Phoenix, AZ", latitude: 33.45, longitude: -112.07)
    let tokyo = AlertPlace(name: "Tokyo, Japan", latitude: 35.68, longitude: 139.69)

    private func places(_ count: Int) -> [AlertPlace] {
        (0..<count).map { AlertPlace(name: "Place \($0)", latitude: Double($0), longitude: Double($0)) }
    }

    @Test func newestFirstAndDeduped() {
        let list = RecentSearches.adding(phoenix, to: [tokyo, phoenix])
        #expect(list == [phoenix, tokyo])
    }

    @Test func nearbyIsTheSamePlace() {
        let nearby = AlertPlace(name: "Downtown Phoenix", latitude: 33.451, longitude: -112.071)
        #expect(RecentSearches.isSame(phoenix, nearby))
        #expect(!RecentSearches.isSame(phoenix, tokyo))
        let list = RecentSearches.adding(nearby, to: [phoenix, tokyo])
        #expect(list == [nearby, tokyo])
    }

    @Test func aSharedNameIsNotTheSamePlace() {
        // Typed coordinates 25 km out in the desert, named for the nearest city.
        let typed = AlertPlace(name: "Phoenix, AZ", latitude: 33.30, longitude: -111.85)
        #expect(!RecentSearches.isSame(phoenix, typed))
        let list = RecentSearches.adding(typed, to: [phoenix, tokyo])
        #expect(list == [typed, phoenix, tokyo])
    }

    @Test func capsAtFive() {
        let list = RecentSearches.adding(phoenix, to: places(5))
        #expect(list.count == RecentSearches.limit)
        #expect(list.first == phoenix)
        #expect(list.last?.name == "Place 3")
    }

    @Test func persistsAndClears() throws {
        let suite = "SearchAboutTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = RecentSearches(defaults: defaults)
        #expect(store.load().isEmpty)
        store.add(tokyo)
        let saved = store.add(phoenix)
        #expect(saved == [phoenix, tokyo])
        #expect(RecentSearches(defaults: defaults).load() == [phoenix, tokyo])
        store.clear()
        #expect(store.load().isEmpty)
    }
}

@Suite struct AboutTests {
    let app = AppVersion(version: "1.3", build: "2026121401")

    @Test func versionText() {
        #expect(app.text == "Version 1.3 (2026121401)")
    }

    @Test func feedbackURLEncodesSubjectAndBody() throws {
        let url = FeedbackMail.url(app: app, systemVersion: "26.2")
        let text = url.absoluteString
        #expect(text.hasPrefix("mailto:support@redmesastudios.com?subject=Every%20Earthquake%20feedback&body="))
        #expect(!text.contains(" "))
        #expect(text.contains("%0D%0AEvery%20Earthquake%201.3%20%282026121401%29%0D%0AiOS%2026.2"))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "subject" }?.value == FeedbackMail.subject)
        #expect(items.first { $0.name == "body" }?.value == FeedbackMail.body(app: app, systemVersion: "26.2"))
    }

    @Test func reservedCharactersAreEncoded() {
        #expect(FeedbackMail.encode("a&b=c+d?e#f/g") == "a%26b%3Dc%2Bd%3Fe%23f%2Fg")
    }

    @Test func linksAreHTTPS() {
        #expect(AboutLinks.support.scheme == "https")
        #expect(AboutLinks.privacy.absoluteString == "https://redmesastudios.com/legal/privacy-policy.html")
    }
}
