import Foundation

/// A feed entry: the event to show plus any other network reports of the same quake folded under it.
struct MergedQuake: Identifiable, Hashable, Sendable {
    let primary: Quake
    let duplicates: [Quake]

    var id: String { primary.id }
    var reportCount: Int { duplicates.count + 1 }
}

/// Folds separate reports of one quake into one entry, on the client.
///
/// Two events are the same quake when USGS already lists one's id in the other's `ids`, or when their origin
/// times are within `maxSeconds`, their epicenters within `maxKilometers` and their magnitudes within
/// `maxMagnitudeGap`. The limits are tight on purpose: a missed merge shows two rows; a wrong merge hides a quake.
enum DuplicateMerger {
    static let maxSeconds: Double = 30
    static let maxKilometers: Double = 50
    static let maxMagnitudeGap: Double = 1.0

    /// Merges in input order. Each group keeps the position of its earliest member in `quakes`.
    static func merge(_ quakes: [Quake]) -> [MergedQuake] {
        var groups: [[Quake]] = []
        for quake in quakes {
            if let index = groups.firstIndex(where: { group in group.contains { isSameEvent($0, quake) } }) {
                groups[index].append(quake)
            } else {
                groups.append([quake])
            }
        }
        return groups.map { group in
            let primary = group.max(by: preferredOrder)!
            return MergedQuake(primary: primary, duplicates: group.filter { $0.id != primary.id })
        }
    }

    static func isSameEvent(_ a: Quake, _ b: Quake) -> Bool {
        guard a.id != b.id else { return true }
        if !a.allIDs.isDisjoint(with: b.allIDs) { return true }
        guard abs(Double(a.time - b.time)) / 1000 <= maxSeconds else { return false }
        if let ma = a.magnitude, let mb = b.magnitude, abs(ma - mb) > maxMagnitudeGap { return false }
        let km = QuakeFormat.kilometersBetween(lat1: a.latitude, lon1: a.longitude, lat2: b.latitude, lon2: b.longitude)
        return km <= maxKilometers
    }

    /// True when `a` is less preferred than `b`: fewer contributing networks, then lower significance,
    /// then an older revision. The id breaks ties so the choice never depends on input order.
    private static func preferredOrder(_ a: Quake, _ b: Quake) -> Bool {
        if a.sourceCount != b.sourceCount { return a.sourceCount < b.sourceCount }
        if (a.sig ?? 0) != (b.sig ?? 0) { return (a.sig ?? 0) < (b.sig ?? 0) }
        if (a.updated ?? 0) != (b.updated ?? 0) { return (a.updated ?? 0) < (b.updated ?? 0) }
        return a.id > b.id
    }
}
