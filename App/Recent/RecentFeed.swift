import Foundation

/// One day of the time-sorted feed, keyed by the start of that day in the person's zone.
struct DaySection: Identifiable, Equatable, Sendable {
    let day: Date
    var entries: [MergedQuake]

    var id: Date { day }
}

/// How many feed entries fall in one band.
struct BandCount: Identifiable, Equatable, Sendable {
    let band: Band
    let count: Int

    var id: Band { band }
}

/// Pure helpers behind the Recent feed.
enum RecentFeed {
    /// Groups entries by the day they happened in `zone`, keeping feed order. Entries from a day that appears
    /// again later join that day's first section, so no header repeats.
    static func daySections(_ entries: [MergedQuake], zone: TimeZone = .current) -> [DaySection] {
        var sections: [DaySection] = []
        var indexByDay: [Date: Int] = [:]
        for entry in entries {
            let day = QuakeFormat.dayStart(entry.primary.date, zone: zone)
            if let index = indexByDay[day] {
                sections[index].entries.append(entry)
            } else {
                indexByDay[day] = sections.count
                sections.append(DaySection(day: day, entries: [entry]))
            }
        }
        return sections
    }

    /// Entries per band, Micro to Major, leaving out bands with none.
    static func bandCounts(_ entries: [MergedQuake]) -> [BandCount] {
        var counts: [Band: Int] = [:]
        for entry in entries { counts[entry.primary.band, default: 0] += 1 }
        return Band.allCases.compactMap { band in
            counts[band].map { BandCount(band: band, count: $0) }
        }
    }

    /// The strongest entry: the highest magnitude, the newer one on a tie. `top` is the window's strongest event
    /// from the server, which may not have loaded into the feed yet; when it is a report of a loaded entry, that
    /// entry wins so its merged reports come along.
    static func strongest(in entries: [MergedQuake], top: Quake? = nil) -> MergedQuake? {
        var candidates = entries
        if let top, !entries.contains(where: { entry in
            DuplicateMerger.isSameEvent(entry.primary, top) || entry.duplicates.contains { DuplicateMerger.isSameEvent($0, top) }
        }) {
            candidates.append(MergedQuake(primary: top, duplicates: []))
        }
        return candidates.max { a, b in
            let ma = a.primary.magnitude ?? -.infinity, mb = b.primary.magnitude ?? -.infinity
            return ma != mb ? ma < mb : a.primary.time < b.primary.time
        }
    }

    /// The entry that holds `quake` (as its primary or a merged report), else `quake` on its own.
    static func entry(for quake: Quake, in entries: [MergedQuake]) -> MergedQuake {
        entries.first { $0.primary.id == quake.id || $0.duplicates.contains { $0.id == quake.id } }
            ?? MergedQuake(primary: quake, duplicates: [])
    }

    /// True when the feed should load again on returning to the foreground.
    static func isStale(lastLoaded: Date?, now: Date, maxAge: TimeInterval) -> Bool {
        guard let lastLoaded else { return true }
        return now.timeIntervalSince(lastLoaded) > maxAge
    }

    /// True when a page this short means the window has no more events.
    static func isLastPage(count: Int, pageSize: Int) -> Bool { count < pageSize }
}

/// Merges duplicates page by page as the feed grows, with the same result as `DuplicateMerger.merge` over every
/// event loaded so far, without comparing each new event to every earlier one.
///
/// A new event can only join a group that shares one of its ids or holds an event within
/// `DuplicateMerger.maxSeconds`, so groups are indexed by id and by time bucket. An event already loaded (offset
/// paging repeats one when new quakes arrive between pages) is skipped.
struct FeedAccumulator: Sendable {
    private(set) var entries: [MergedQuake] = []
    /// Raw events received, including skipped repeats; the next page starts here.
    private(set) var receivedCount = 0

    private var groups: [[Quake]] = []
    private var groupsByID: [String: [Int]] = [:]
    private var groupsByBucket: [Int64: [Int]] = [:]
    private var seen: Set<String> = []

    private static let bucketWidth = Int64(DuplicateMerger.maxSeconds * 1000)

    mutating func add(_ quakes: [Quake]) {
        receivedCount += quakes.count
        var touched: Set<Int> = []
        for quake in quakes where seen.insert(quake.id).inserted {
            let index = matchingGroup(for: quake) ?? {
                groups.append([])
                return groups.count - 1
            }()
            groups[index].append(quake)
            for id in quake.allIDs { groupsByID[id, default: []].append(index) }
            groupsByBucket[Self.bucket(quake), default: []].append(index)
            touched.insert(index)
        }
        for index in touched.sorted() {
            // Re-merging one group alone yields exactly one entry with the same primary as a full merge.
            guard let merged = DuplicateMerger.merge(groups[index]).first else { continue }
            if index < entries.count {
                entries[index] = merged
            } else {
                entries.append(merged)
            }
        }
    }

    private func matchingGroup(for quake: Quake) -> Int? {
        var candidates = Set(quake.allIDs.flatMap { groupsByID[$0] ?? [] })
        let bucket = Self.bucket(quake)
        for neighbor in (bucket - 1)...(bucket + 1) {
            candidates.formUnion(groupsByBucket[neighbor] ?? [])
        }
        return candidates.sorted().first { index in
            groups[index].contains { DuplicateMerger.isSameEvent($0, quake) }
        }
    }

    private static func bucket(_ quake: Quake) -> Int64 {
        Int64((Double(quake.time) / Double(bucketWidth)).rounded(.down))
    }
}
