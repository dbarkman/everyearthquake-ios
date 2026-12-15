import Foundation
import Testing
@testable import EveryEarthquake

@Suite struct WidgetLogicTests {
    private func quake(_ id: String, _ magnitude: Double, minutesAgo: Int64, latitude: Double = 0, longitude: Double = 0,
                       sources: String? = nil, place: String? = nil) -> Quake {
        Quake(id: id, magnitude: magnitude, time: 1_797_300_000_000 - minutesAgo * 60_000, sources: sources,
              latitude: latitude, longitude: longitude, place: place ?? "Place \(id)")
    }

    @Test func queryCoversAWeekFromM4AndADayBelow() {
        let four = LatestQuakesSelection.query(minMagnitude: 4)
        #expect(four.interval == "P7D")
        #expect(four.minMagnitude == 4)
        #expect(four.type == "earthquake")
        #expect(four.sort == .time)
        #expect(four.count == 30)

        let low = LatestQuakesSelection.query(minMagnitude: 2.5)
        #expect(low.interval == "P1D")
        #expect(low.minMagnitude == 2.5)

        let all = LatestQuakesSelection.query(minMagnitude: 0)
        #expect(all.interval == "P1D")
        #expect(all.minMagnitude == nil)
    }

    @Test func latestKeepsTheNewestThreeNewestFirst() {
        let quakes = [
            quake("a", 4.1, minutesAgo: 50, latitude: 10),
            quake("b", 4.2, minutesAgo: 5, latitude: 20),
            quake("c", 4.3, minutesAgo: 30, latitude: 30),
            quake("d", 4.4, minutesAgo: 10, latitude: 40),
        ]
        let latest = LatestQuakesSelection.latest(quakes)
        #expect(latest.map(\.id) == ["b", "d", "c"])
        #expect(latest.first?.place == "Place b")
    }

    @Test func latestFoldsDuplicateReports() {
        let quakes = [
            quake("us1", 4.6, minutesAgo: 1, sources: ",us,"),
            quake("ak1", 4.5, minutesAgo: 1, sources: ",ak,us,"),
            quake("far", 4.0, minutesAgo: 20, latitude: 40),
        ]
        let latest = LatestQuakesSelection.latest(quakes)
        #expect(latest.map(\.id) == ["ak1", "far"])
    }

    @Test func contentPrefersFreshThenLastGoodForTheSameMagnitude() {
        let one = WidgetQuake(id: "x", magnitude: 4.2, place: "Somewhere", time: 0)
        let lastGood = LatestQuakesSnapshot(minMagnitude: 4, quakes: [one])

        #expect(LatestQuakesSelection.content(fetched: [], lastGood: lastGood, minMagnitude: 4) == .empty)
        #expect(LatestQuakesSelection.content(fetched: [one], lastGood: nil, minMagnitude: 4) == .quakes([one]))
        #expect(LatestQuakesSelection.content(fetched: nil, lastGood: lastGood, minMagnitude: 4) == .quakes([one]))
        #expect(LatestQuakesSelection.content(fetched: nil, lastGood: lastGood, minMagnitude: 2.5) == .unreachable)
        #expect(LatestQuakesSelection.content(fetched: nil, lastGood: nil, minMagnitude: 4) == .unreachable)
    }

    @Test func snapshotRoundTrips() throws {
        let snapshot = LatestQuakesSnapshot(minMagnitude: 4, quakes: [WidgetQuake(id: "x", magnitude: nil, place: "Sea", time: 12)])
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(LatestQuakesSnapshot.self, from: data)
        #expect(decoded == snapshot)
    }

    @Test func ticksEveryMinuteUntilTheNextRefresh() {
        let start = Date(timeIntervalSince1970: 1_000)
        let dates = LatestQuakesSelection.tickDates(from: start)
        #expect(dates.count == 30)
        #expect(dates.first == start)
        #expect(dates.last == start.addingTimeInterval(29 * 60))
    }

    @Test func wordsMatchMagnitudeAndInterval() {
        #expect(LatestQuakesSelection.header(minMagnitude: 4) == "Quakes \(QuakeFormat.magnitudeLabel(4))+")
        #expect(LatestQuakesSelection.header(minMagnitude: 0) == "All quakes")
        #expect(LatestQuakesSelection.emptyText(minMagnitude: 4) == "No quakes of \(QuakeFormat.magnitudeLabel(4))+ this week")
        #expect(LatestQuakesSelection.emptyText(minMagnitude: 2.5) == "No quakes of \(QuakeFormat.magnitudeLabel(2.5))+ today")
        #expect(LatestQuakesSelection.emptyText(minMagnitude: 0) == "No quakes today")
    }

    @Test func accessibilityTextIsOneSentence() {
        let now = Date(timeIntervalSince1970: 10_000)
        let quake = WidgetQuake(id: "x", magnitude: 4.5, place: "7 km WSW of Manhattan Beach, CA", time: 10_000 * 1000)
        let text = LatestQuakesSelection.accessibilityText(quake, now: now)
        #expect(text == "Magnitude \(QuakeFormat.magnitude(4.5)), Light, 7 km WSW of Manhattan Beach, CA, just now")
    }

    @Test func widgetQuakeKeepsTheDisplayFields() {
        let source = Quake(id: "ci1", magnitude: 3.0, time: 1_797_295_698_250, latitude: 33.2, longitude: -116.7,
                           place: "6 km N of Lake Henshaw, CA")
        let quake = WidgetQuake(source)
        #expect(quake.id == "ci1")
        #expect(quake.place == "6 km N of Lake Henshaw, CA")
        #expect(quake.date == source.date)
        #expect(quake.band == .minor)
    }
}
