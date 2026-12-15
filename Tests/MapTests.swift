import CoreLocation
import Foundation
import Testing
@testable import EveryEarthquake

@Suite struct MarkerDiameterTests {
    @Test func growsWithMagnitudeAndClamps() {
        let sizes = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0].map { MapGeometry.markerDiameter(magnitude: $0, base: 10) }
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0 < $1 })
        let major = MapGeometry.markerDiameter(magnitude: 7.5, base: 10)
        let huge = MapGeometry.markerDiameter(magnitude: 9.1, base: 10)
        #expect(abs(Double(major) - 10 * MapGeometry.maxScale) < 0.0001)
        #expect(huge == major)
    }

    @Test func smallAndMissingMagnitudesUseTheBase() {
        #expect(MapGeometry.markerDiameter(magnitude: nil, base: 9) == 9)
        #expect(MapGeometry.markerDiameter(magnitude: -0.4, base: 9) == 9)
        #expect(MapGeometry.markerDiameter(magnitude: 0.8, base: 9) == 9)
    }

    @Test func respectsTheShapeMinimum() {
        #expect(MapGeometry.markerDiameter(magnitude: 1.2, base: 9, minimum: 22) == 22)
        let large = MapGeometry.markerDiameter(magnitude: 6.5, base: 9, minimum: 22)
        #expect(large > 22)
    }
}

@Suite struct DrawingOrderTests {
    private func entry(_ id: String, _ magnitude: Double?, time: Int64) -> MergedQuake {
        MergedQuake(primary: Quake(id: id, magnitude: magnitude, time: time, latitude: 0, longitude: 0), duplicates: [])
    }

    @Test func largerQuakesDrawLast() {
        let ordered = MapGeometry.drawingOrder([
            entry("a", 5.1, time: 1), entry("b", nil, time: 2), entry("c", 1.2, time: 3), entry("d", 7.0, time: 4),
        ])
        #expect(ordered.map(\.id) == ["b", "c", "a", "d"])
    }

    @Test func newerDrawsOnTopAtEqualMagnitude() {
        let ordered = MapGeometry.drawingOrder([entry("new", 3.0, time: 20), entry("old", 3.0, time: 10)])
        #expect(ordered.map(\.id) == ["old", "new"])
    }

    @Test func samplesComeOutAscending() {
        let ordered = MapGeometry.drawingOrder(DuplicateMerger.merge(SampleQuakes.all))
        let magnitudes = ordered.compactMap(\.primary.magnitude)
        #expect(magnitudes == magnitudes.sorted())
    }
}

@Suite struct FittingRegionTests {
    private func point(_ lat: Double, _ lon: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    @Test func emptyFitsTheWorld() {
        let region = MapGeometry.fittingRegion(for: [])
        #expect(region.span.longitudeDelta == 360)
        #expect(region.center.latitude == MapGeometry.world.center.latitude)
    }

    @Test func singleQuakeGetsTheMinimumSpan() {
        let region = MapGeometry.fittingRegion(for: [point(33.3, -116.8)], minimumSpan: 4)
        #expect(region.span.latitudeDelta == 4)
        #expect(region.span.longitudeDelta == 4)
        #expect(abs(region.center.longitude - -116.8) < 0.0001)
    }

    @Test func californiaClusterStaysTight() {
        let region = MapGeometry.fittingRegion(for: [point(32.7, -115.4), point(35.0, -117.7), point(33.9, -118.5)], padding: 1.0)
        #expect(abs(region.center.latitude - 33.85) < 0.0001)
        #expect(abs(region.center.longitude - -116.95) < 0.0001)
        #expect(abs(region.span.longitudeDelta - 4) < 0.0001)
    }

    @Test func quakesAcrossTheAntimeridianFitNarrowly() {
        // Fiji (179.8° E) and the Aleutians at 179° W are 1.2° apart, not 358.8°.
        let region = MapGeometry.fittingRegion(for: [point(-25.3, 179.8), point(51.7, -179.0)], padding: 1.0, minimumSpan: 0)
        #expect(abs(region.span.longitudeDelta - 1.2) < 0.0001)
        #expect(abs(abs(region.center.longitude) - 179.6) < 0.0001)
    }

    @Test func worldwideQuakesSpanTheGlobe() {
        let region = MapGeometry.fittingRegion(for: [point(0, -150), point(0, -90), point(0, -30), point(0, 30), point(0, 90), point(0, 150)])
        #expect(region.span.longitudeDelta == 360)
    }

    @Test func latitudeSpanStaysValid() {
        let region = MapGeometry.fittingRegion(for: [point(-89, 0), point(89, 10)])
        #expect(region.span.latitudeDelta <= 170)
        #expect(abs(region.center.latitude) <= 80)
    }

    @Test(arguments: [(190.0, -170.0), (-180.0, -180.0), (180.0, -180.0), (-540.0, -180.0), (45.0, 45.0)])
    func normalizesLongitude(input: Double, expected: Double) {
        #expect(MapGeometry.normalizedLongitude(input) == expected)
    }
}

@Suite struct MapRefreshTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func reloadsWhenEmptyChangedOrStale() {
        #expect(MapGeometry.needsReload(loadedAt: nil, loadedWindow: nil, window: .day, now: now))
        #expect(MapGeometry.needsReload(loadedAt: now, loadedWindow: .day, window: .week, now: now))
        #expect(MapGeometry.needsReload(loadedAt: now.addingTimeInterval(-61), loadedWindow: .day, window: .day, now: now))
        #expect(!MapGeometry.needsReload(loadedAt: now.addingTimeInterval(-30), loadedWindow: .day, window: .day, now: now))
    }

    @Test func weekAsksForM25AndUp() {
        #expect(MapWindow.week.query.interval == "P7D")
        #expect(MapWindow.week.query.minMagnitude == 2.5)
        #expect(MapWindow.day.query.interval == "P1D")
        #expect(MapWindow.day.query.minMagnitude == nil)
        #expect(MapWindow.week.legendNote.contains("M2.5+"))
    }
}

@Suite struct MapTextTests {
    private let english = Locale(identifier: "en_US")

    @Test func markerLabelReadsAsASentence() {
        let quake = Quake(id: "x", magnitude: 4.2, time: 1_800_000_000_000, latitude: 0, longitude: 0,
                          place: "12 km N of Ridgecrest, CA")
        let label = MapText.markerLabel(quake, now: quake.date.addingTimeInterval(3 * 3600), locale: english)
        #expect(label.hasPrefix("Magnitude 4.2, Light, 12 km N of Ridgecrest, CA, "))
        #expect(label.contains("3"))
    }

    @Test func markerLabelKeepsOneDecimalAndNamesNonQuakes() {
        let blast = Quake(id: "x", magnitude: 3, type: "quarry blast", time: 0, latitude: 0, longitude: 0, place: "X")
        let label = MapText.markerLabel(blast, now: blast.date.addingTimeInterval(600), locale: english)
        #expect(label.hasPrefix("Magnitude 3.0, Minor, X, "))
        #expect(label.hasSuffix(", Quarry Blast"))
    }

    @Test func threeClocksWithZones() {
        let clocks = MapText.clocks(for: SampleQuakes.small, userZone: TimeZone(identifier: "America/Phoenix")!, locale: english)
        #expect(clocks.count == 3)
        #expect(clocks[0].time.hasSuffix("· UTC−8"))
        #expect(clocks[1].time.hasSuffix("· UTC−7"))
        #expect(!clocks[2].time.contains("·"))
    }

    @Test func estimatedZoneIsMarkedApproximate() {
        let quake = Quake(id: "x", magnitude: 2, time: 0, latitude: 0, longitude: -116.7)
        let clocks = MapText.clocks(for: quake, userZone: .gmt, locale: english)
        #expect(clocks[0].time.hasSuffix("· ≈UTC−8"))
    }
}
