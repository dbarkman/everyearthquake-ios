import Foundation
import Testing
@testable import EveryEarthquake

@Suite struct QuakeSortTests {
    private func items(_ sort: QuakeSort) -> [URLQueryItem] {
        QuakeQuery(sort: sort).queryItems
    }

    @Test(arguments: [
        (QuakeSort.time, "time"), (.magnitude, "magnitude"), (.felt, "felt"), (.significance, "sig"),
        (.shaking, "mmi"), (.feltIntensity, "cdi DESC,felt"),
    ])
    func descendingSortsSendOnlyOrderBy(sort: QuakeSort, orderBy: String) {
        #expect(items(sort).contains(URLQueryItem(name: "orderBy", value: orderBy)))
        #expect(!items(sort).contains { $0.name == "order" })
        #expect(QuakeQuery(sort: sort).order == .descending)
    }

    @Test func oldestAsksForTimeAscending() {
        let query = QuakeQuery(sort: .oldest)
        #expect(query.order == .ascending)
        #expect(query.queryItems.contains(URLQueryItem(name: "orderBy", value: "time")))
        #expect(query.queryItems.contains(URLQueryItem(name: "order", value: "ASC")))
    }

    @Test func pickerOffersEveryOrderNewestFirst() {
        #expect(QuakeSort.allCases.first == .time)
        #expect(QuakeSort.allCases.map(\.label) == [
            "Newest", "Oldest", "Strongest", "Most felt", "Most significant", "Strongest shaking", "Felt intensity",
        ])
        #expect(Set(QuakeSort.allCases.map(\.summaryText)).count == QuakeSort.allCases.count)
    }

    @Test func onlyTimeOrdersAreChronological() {
        #expect(QuakeSort.allCases.filter(\.isChronological) == [.time, .oldest])
    }

    @Test func savedRawValuesNeverChange() {
        // Saved filters store these; changing one would reset a person's saved order.
        #expect(QuakeSort.allCases.map(\.rawValue) == ["time", "oldest", "magnitude", "felt", "sig", "mmi", "cdi DESC,felt"])
    }

    @Test func countsLeaveOutTheSort() {
        // bandCounts strips the sort and paging; `order` must go with `orderBy`.
        var items = QuakeQuery(sort: .oldest).queryItems
        items.removeAll { ["orderBy", "order", "count", "start"].contains($0.name) }
        #expect(!items.contains { $0.name.hasPrefix("order") })
    }

    @Test func noTimeFilterCoversAllHistory() {
        let query = QuakeQuery(interval: nil, sort: .oldest)
        #expect(!query.queryItems.contains { ["interval", "startDate", "endDate"].contains($0.name) })
    }
}

@Suite struct RecentSortTests {
    @Test func newSortsSummarizeAndSave() throws {
        #expect(RecentFilters(sort: .oldest).summary == "Oldest first")
        #expect(RecentFilters(sort: .shaking).summary == "Strongest shaking first")
        #expect(RecentFilters(sort: .feltIntensity).summary == "Highest felt intensity first")
        for sort in QuakeSort.allCases {
            let filters = RecentFilters(minMagnitude: 2, sort: sort)
            let data = try JSONEncoder().encode(filters)
            #expect(try JSONDecoder().decode(RecentFilters.self, from: data) == filters)
        }
    }

    @Test func olderSavesStillDecode() throws {
        for (raw, sort) in [("time", QuakeSort.time), ("magnitude", .magnitude), ("felt", .felt), ("sig", .significance)] {
            let json = #"{"minMagnitude":2,"sort":"\#(raw)","includeOtherEvents":true}"#
            let filters = try JSONDecoder().decode(RecentFilters.self, from: Data(json.utf8))
            #expect(filters == RecentFilters(minMagnitude: 2, sort: sort, includeOtherEvents: true))
        }
    }

    @Test func oldestFeedAsksAscendingAndKeepsDayHeaders() {
        let range = RecentRange(start: Date(timeIntervalSince1970: 1_797_000_000), end: Date(timeIntervalSince1970: 1_797_600_000))
        let query = RecentFilters(sort: .oldest).query(range: range, start: 0, count: 200)
        #expect(query.queryItems.contains(URLQueryItem(name: "order", value: "ASC")))
        // The Strongest card still asks for the single strongest, newest-first rules.
        let strongest = RecentFilters(sort: .oldest).strongestQuery(range: range)
        #expect(strongest.sort == .magnitude)
        #expect(!strongest.queryItems.contains { $0.name == "order" })
    }

    @Test func oldestFeedGroupsByDayInFeedOrder() {
        let quakes = SampleQuakes.all.sorted { $0.time < $1.time }
        let sections = RecentFeed.daySections(DuplicateMerger.merge(quakes), zone: TimeZone(identifier: "UTC")!)
        #expect(sections.map(\.day) == sections.map(\.day).sorted())
    }
}

@MainActor @Suite struct RecentSortModelTests {
    @Test func oldestFirstKeepsDayHeaders() {
        let name = "RecentSortModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let model = RecentModel(defaults: defaults, fetch: { _ in [] }, count: { _ in [] })
        model.apply(RecentFilters(sort: .oldest))
        #expect(model.groupsByDay)
        model.apply(RecentFilters(sort: .shaking))
        #expect(!model.groupsByDay)
    }
}
