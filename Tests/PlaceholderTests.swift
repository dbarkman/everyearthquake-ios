import Testing
@testable import EveryEarthquake

@Test func bandsFollowUSGSClasses() {
    #expect(Band(magnitude: 2.99) == .micro)
    #expect(Band(magnitude: 5.0) == .moderate)
}
