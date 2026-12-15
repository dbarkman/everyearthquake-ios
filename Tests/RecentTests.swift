import Foundation
import Testing
@testable import EveryEarthquake

private func isolatedDefaults() -> UserDefaults {
    let name = "RecentTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

/// Distinct quakes ten minutes apart and a degree apart, so none merge.
private func distinctQuakes(_ count: Int, from offset: Int = 0) -> [Quake] {
    (offset..<(offset + count)).map { i in
        Quake(id: "q\(i)", magnitude: Double(i % 7), time: 1_797_000_000_000 - Int64(i) * 600_000,
              latitude: Double(i % 80), longitude: Double(i % 170))
    }
}

@Suite struct RecentFiltersTests {
    @Test func defaultsHaveNoSummary() {
        let filters = RecentFilters()
        #expect(filters.isDefault)
        #expect(filters.summary == nil)
    }

    @Test func summaryListsWhatChanged() {
        let filters = RecentFilters(minMagnitude: 2, sort: .magnitude)
        #expect(filters.summary == "M\(QuakeFormat.magnitude(2))+ · Strongest first")
        #expect(!filters.isDefault)
    }

    @Test func missingAndUnknownKeysDecodeToDefaults() throws {
        let partial = try JSONDecoder().decode(RecentFilters.self, from: Data(#"{"minMagnitude":3}"#.utf8))
        #expect(partial == RecentFilters(minMagnitude: 3))
        let odd = try JSONDecoder().decode(RecentFilters.self, from: Data(#"{"sort":"distance","extra":1}"#.utf8))
        #expect(odd == RecentFilters())
    }

    @Test func savedFiltersLoadBack() {
        let defaults = isolatedDefaults()
        #expect(RecentFilters.load(from: defaults) == RecentFilters())
        let filters = RecentFilters(minMagnitude: 4, sort: .felt, includeOtherEvents: true)
        filters.save(to: defaults)
        #expect(RecentFilters.load(from: defaults) == filters)
    }

    @Test func queryFollowsFilters() {
        let all = RecentFilters().query(window: .week, start: 400, count: 200)
        #expect(all.interval == "P7D")
        #expect(all.minMagnitude == nil)
        #expect(all.type == "earthquake")
        #expect(all.sort == .time)
        #expect(all.start == 400)
        #expect(all.count == 200)

        let filtered = RecentFilters(minMagnitude: 2.5, sort: .significance, includeOtherEvents: true)
            .query(window: .hour, start: 0, count: 200)
        #expect(filtered.interval == "PT1H")
        #expect(filtered.minMagnitude == 2.5)
        #expect(filtered.type == nil)
        #expect(filtered.queryItems.contains(URLQueryItem(name: "orderBy", value: "sig")))
    }

    @Test func strongestQueryAsksForOneByMagnitude() {
        let query = RecentFilters(minMagnitude: 3).strongestQuery(window: .month)
        #expect(query.sort == .magnitude)
        #expect(query.count == 1)
        #expect(query.interval == "P30D")
        #expect(query.minMagnitude == 3)
    }

    @Test func magnitudeChoicesShowOneDecimal() {
        #expect(RecentFilters.magnitudeChoiceLabel(0) == "All")
        let three = RecentFilters.magnitudeChoiceLabel(3)
        #expect(three.contains(QuakeFormat.magnitude(3)))
        #expect(three.contains(Band.minor.word))
    }
}

@Suite struct RecentFeedTests {
    private let utc = TimeZone(identifier: "UTC")!

    @Test func sectionsGroupByDayInFeedOrder() {
        let entries = DuplicateMerger.merge(SampleQuakes.all.sorted { $0.time > $1.time })
        let sections = RecentFeed.daySections(entries, zone: utc)
        #expect(sections.map(\.entries.count).reduce(0, +) == entries.count)
        #expect(sections.map(\.day) == sections.map(\.day).sorted(by: >))
        for section in sections {
            #expect(section.entries.allSatisfy { QuakeFormat.dayStart($0.primary.date, zone: utc) == section.day })
        }
    }

    @Test func aDayThatReturnsJoinsItsFirstSection() {
        let day1 = Quake(id: "a", magnitude: 1, time: 1_797_000_000_000, latitude: 0, longitude: 0)
        let day2 = Quake(id: "b", magnitude: 1, time: 1_797_000_000_000 - 86_400_000, latitude: 10, longitude: 10)
        let day1Again = Quake(id: "c", magnitude: 1, time: 1_797_000_000_000 - 60_000, latitude: 20, longitude: 20)
        let entries = [day1, day2, day1Again].map { MergedQuake(primary: $0, duplicates: []) }
        let sections = RecentFeed.daySections(entries, zone: utc)
        #expect(sections.count == 2)
        #expect(sections[0].entries.map(\.id) == ["a", "c"])
    }

    @Test func bandCountsSkipEmptyBandsInOrder() {
        let counts = RecentFeed.bandCounts(DuplicateMerger.merge(SampleQuakes.all))
        #expect(counts.map(\.band) == counts.map(\.band).sorted())
        #expect(counts.allSatisfy { $0.count > 0 })
        #expect(counts.first { $0.band == .micro }?.count == 4)
        #expect(counts.first { $0.band == .major } == nil)
    }

    @Test func strongestIsTheHighestMagnitude() {
        let entries = DuplicateMerger.merge(SampleQuakes.all)
        #expect(RecentFeed.strongest(in: entries)?.id == "us6000uh7x")
        #expect(RecentFeed.strongest(in: []) == nil)
    }

    @Test func strongestTakesTheServerTopWhenNotLoaded() {
        let entries = DuplicateMerger.merge([SampleQuakes.small])
        let strongest = RecentFeed.strongest(in: entries, top: SampleQuakes.offshore)
        #expect(strongest?.id == SampleQuakes.offshore.id)
    }

    @Test func strongestPrefersTheLoadedEntryForTheSameEvent() {
        let primary = Quake(id: "ci1", magnitude: 5.2, time: 1_000_000, sources: ",ci,us,", latitude: 34, longitude: -118)
        let report = Quake(id: "us1", magnitude: 5.3, time: 1_004_000, latitude: 34.01, longitude: -118.02)
        let entry = MergedQuake(primary: primary, duplicates: [report])
        let strongest = RecentFeed.strongest(in: [entry], top: report)
        #expect(strongest == entry)
    }

    @Test func entryForAQuakeFindsMergedReports() {
        let primary = Quake(id: "ci1", magnitude: 5.2, time: 1_000_000, latitude: 34, longitude: -118)
        let report = Quake(id: "us1", magnitude: 5.3, time: 1_004_000, latitude: 34.01, longitude: -118.02)
        let entry = MergedQuake(primary: primary, duplicates: [report])
        #expect(RecentFeed.entry(for: report, in: [entry]) == entry)
        #expect(RecentFeed.entry(for: SampleQuakes.small, in: [entry]).duplicates.isEmpty)
    }

    @Test func staleAfterAMinute() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(RecentFeed.isStale(lastLoaded: nil, now: now, maxAge: 60))
        #expect(!RecentFeed.isStale(lastLoaded: now.addingTimeInterval(-30), now: now, maxAge: 60))
        #expect(RecentFeed.isStale(lastLoaded: now.addingTimeInterval(-61), now: now, maxAge: 60))
    }

    @Test func shortPageIsTheLast() {
        #expect(RecentFeed.isLastPage(count: 37, pageSize: 200))
        #expect(!RecentFeed.isLastPage(count: 200, pageSize: 200))
    }
}

@Suite struct FeedAccumulatorTests {
    @Test(arguments: [1, 3, 5, 13])
    func pagesMergeLikeOneFullMerge(pageSize: Int) {
        let quakes = SampleQuakes.all.sorted { $0.time > $1.time }
        var feed = FeedAccumulator()
        for start in stride(from: 0, to: quakes.count, by: pageSize) {
            feed.add(Array(quakes[start..<min(start + pageSize, quakes.count)]))
        }
        #expect(feed.entries == DuplicateMerger.merge(quakes))
        #expect(feed.receivedCount == quakes.count)
    }

    @Test func duplicatesAcrossAPageBoundaryMerge() {
        let a = Quake(id: "ci1", magnitude: 3.1, time: 1_000_000, sources: ",ci,", latitude: 34, longitude: -118)
        let b = Quake(id: "us1", magnitude: 3.2, time: 1_020_000, sources: ",us,ak,", latitude: 34.05, longitude: -118.1)
        let other = Quake(id: "nc1", magnitude: 2, time: 900_000, latitude: 38, longitude: -122)
        var feed = FeedAccumulator()
        feed.add([a])
        feed.add([b, other])
        #expect(feed.entries == DuplicateMerger.merge([a, b, other]))
        #expect(feed.entries.count == 2)
        #expect(feed.entries[0].primary.id == "us1")
        #expect(feed.entries[0].reportCount == 2)
    }

    @Test func aRepeatedEventIsSkipped() {
        var feed = FeedAccumulator()
        feed.add(distinctQuakes(3))
        feed.add(distinctQuakes(3, from: 2))
        #expect(feed.entries.map(\.id) == ["q0", "q1", "q2", "q3", "q4"])
        #expect(feed.entries.allSatisfy { $0.reportCount == 1 })
        #expect(feed.receivedCount == 6)
    }
}

@MainActor
@Suite struct RecentModelTests {
    /// Serves a 200-event first page and a 50-event second page, recording each query.
    private final class FakeServer: @unchecked Sendable {
        private let lock = NSLock()
        private var queries: [QuakeQuery] = []

        var received: [QuakeQuery] { lock.withLock { queries } }

        func fetch(_ query: QuakeQuery) -> [Quake] {
            lock.withLock { queries.append(query) }
            if query.count == 1 { return [Quake(id: "top", magnitude: 6.8, time: 1_797_000_000_000, latitude: -20, longitude: 170)] }
            return query.start == 0 ? distinctQuakes(200) : distinctQuakes(50, from: query.start)
        }
    }

    @Test func pagesUntilAShortPage() async {
        let server = FakeServer()
        let model = RecentModel(defaults: isolatedDefaults(), fetch: { server.fetch($0) })
        await model.activate()
        #expect(model.phase == .loaded)
        #expect(model.entries.count == 200)
        #expect(model.paging == .idle)
        #expect(model.strongest?.id == "top")
        #expect(model.groupsByDay)

        await model.loadMore()
        #expect(model.entries.count == 250)
        #expect(model.paging == .exhausted)
        #expect(server.received.last?.start == 200)

        await model.loadMore()
        #expect(server.received.count == 3)
    }

    @Test func applyingFiltersSavesThemAndChangesTheKey() {
        let defaults = isolatedDefaults()
        let model = RecentModel(defaults: defaults, fetch: { _ in [] })
        let before = model.key
        let filters = RecentFilters(minMagnitude: 5, sort: .magnitude)
        model.apply(filters)
        #expect(model.key != before)
        #expect(!model.groupsByDay)
        #expect(RecentFilters.load(from: defaults) == filters)
    }

    @Test func aFailedFirstLoadShowsTheError() async {
        let model = RecentModel(defaults: isolatedDefaults(), fetch: { _ in throw APIError.offline })
        await model.activate()
        #expect(model.phase == .failed(APIError.offline.localizedDescription))
        #expect(model.entries.isEmpty)
    }

    @Test func returningSoonKeepsTheFeed() async {
        let server = FakeServer()
        let model = RecentModel(defaults: isolatedDefaults(), fetch: { server.fetch($0) })
        let start = Date.now
        await model.activate(now: start)
        let calls = server.received.count
        await model.activate(now: start.addingTimeInterval(30))
        #expect(server.received.count == calls)
        await model.refreshIfStale(now: start.addingTimeInterval(90))
        #expect(server.received.count > calls)
        #expect(model.entries.count == 200)
    }

    /// Holds the next first-page request until released, so a test can act while a reload is in flight.
    private final class GatedServer: @unchecked Sendable {
        let server = FakeServer()
        private let lock = NSLock()
        private var holding = false
        private var waiting: CheckedContinuation<Void, Never>?

        func holdNextFirstPage() { lock.withLock { holding = true } }

        var isHolding: Bool { lock.withLock { waiting != nil } }

        func release() {
            let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                defer { waiting = nil }
                return waiting
            }
            continuation?.resume()
        }

        func fetch(_ query: QuakeQuery) async -> [Quake] {
            if query.start == 0, query.count != 1, lock.withLock({ holding }) {
                await withCheckedContinuation { continuation in
                    lock.withLock {
                        holding = false
                        waiting = continuation
                    }
                }
            }
            return server.fetch(query)
        }
    }

    @Test func aPageAskedForDuringAReloadWaitsForIt() async {
        let gated = GatedServer()
        let model = RecentModel(defaults: isolatedDefaults(), fetch: { await gated.fetch($0) })
        await model.activate()
        let keyBefore = model.pageKey

        gated.holdNextFirstPage()
        let refresh = Task { await model.reload(clearing: false) }
        while !gated.isHolding { await Task.yield() }
        await model.loadMore()
        #expect(!gated.server.received.contains { $0.start == 200 })

        gated.release()
        await refresh.value
        #expect(model.pageKey != keyBefore)
        await model.loadMore()
        #expect(gated.server.received.last?.start == 200)
        #expect(model.entries.count == 250)
    }

    @Test func aFailedRefreshLeavesAFinishedFeedFinished() async {
        final class Flaky: @unchecked Sendable {
            let lock = NSLock()
            var failing = false
        }
        let flaky = Flaky()
        let model = RecentModel(defaults: isolatedDefaults(), fetch: { query in
            if flaky.lock.withLock({ flaky.failing }) { throw APIError.offline }
            return query.count == 1 ? [] : distinctQuakes(30)
        })
        await model.activate()
        #expect(model.paging == .exhausted)

        flaky.lock.withLock { flaky.failing = true }
        await model.reload(clearing: false)
        #expect(model.phase == .failed(APIError.offline.localizedDescription))
        #expect(model.entries.count == 30)
        #expect(model.paging == .exhausted)
    }
}
