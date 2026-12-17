import Foundation
import Testing
@testable import EveryEarthquake

@Suite struct DetailLadderTests {
    @Test(arguments: [(Band.micro, 1), (.minor, 2), (.light, 3), (.moderate, 4), (.strong, 5), (.major, 6)] as [(Band, Int)])
    func fillCount(band: Band, filled: Int) {
        #expect(DetailFacts.ladderFillCount(for: band) == filled)
    }

    @Test func bandLineAndTitle() {
        #expect(DetailFacts.bandLine(.light) == "Light · 4 to 4.9")
        #expect(DetailFacts.bandLine(.micro) == "Micro · under 3")
        let quake = Quake(id: "x", magnitude: 5, time: 0, latitude: 0, longitude: 0)
        #expect(DetailFacts(quake: quake).navigationTitle == "M5.0 Moderate")
    }
}

@Suite struct DetailPlaceTests {
    @Test func agreeingPlacesShowNoHint() {
        // State code, US state name, country prefix, plain country, and a USGS country code.
        #expect(DetailFacts.placeHint(usgsPlace: "6 km N of Lake Henshaw, CA", subnational: "California", country: "United States of America") == nil)
        #expect(DetailFacts.placeHint(usgsPlace: "83 km ENE of Port Alsworth, Alaska", subnational: "Alaska", country: "United States of America") == nil)
        #expect(DetailFacts.placeHint(usgsPlace: "46 km ENE of Ossora, Russia", subnational: "Kamchatskiy kray", country: "Russian Federation") == nil)
        #expect(DetailFacts.placeHint(usgsPlace: "73 km ENE of Dingxi, China", subnational: "Gansu Sheng", country: "China") == nil)
        #expect(DetailFacts.placeHint(usgsPlace: "20 km S of San Felipe, B.C., MX", subnational: "Baja California", country: "México") == nil)
        #expect(DetailFacts.placeHint(usgsPlace: "7 km WSW of Manhattan Beach, CA", subnational: "", country: "United States of America") == nil)
        #expect(DetailFacts.placeHint(usgsPlace: "Fiji region", subnational: nil, country: "Fiji") == nil)
        #expect(DetailFacts.placeHint(usgsPlace: "12 km SW of Sindirgi, Turkey", subnational: "Balıkesir", country: "Türkiye") == nil)
    }

    @Test func disagreeingStateShowsHint() {
        let hint = DetailFacts.placeHint(usgsPlace: "12 km NE of Stateline, NV", subnational: "California", country: "United States of America")
        #expect(hint == "12 km NE of Stateline, NV")
        #expect(DetailFacts.placeHint(usgsPlace: "Kermadec Islands region", subnational: nil, country: "New Zealand") == "Kermadec Islands region")
        // A province named like a neighboring country is still a disagreement.
        #expect(DetailFacts.placeHint(usgsPlace: "40 km SW of Vanimo, Papua New Guinea", subnational: "Papua", country: "Indonesia") != nil)
        // "CA" must not match Canada by prefix.
        #expect(DetailFacts.placeHint(usgsPlace: "30 km W of Ferndale, CA", subnational: nil, country: "Canada") != nil)
    }

    @Test func nothingToCompareShowsNoHint() {
        #expect(DetailFacts.placeHint(usgsPlace: "south of the Fiji Islands", subnational: "", country: "") == nil)
        #expect(DetailFacts.placeHint(usgsPlace: nil, subnational: "California", country: "United States of America") == nil)
    }

    @Test func placeLineUsesBigDataCloudAndNeverRepeatsTheTitle() {
        let dingxi = DetailFacts(quake: SampleQuakes.quake("us7000u61t"))
        #expect(dingxi.placeLine == "Baiyin, Gansu Sheng, China")
        #expect(dingxi.placeHint == nil)
        let offshore = DetailFacts(quake: SampleQuakes.offshore)
        #expect(offshore.placeLine == "Indian Ocean")
        #expect(offshore.placeHint == nil)
        let bare = DetailFacts(quake: Quake(id: "x", magnitude: 3, time: 0, latitude: 0, longitude: 0, place: "Somewhere, CA"))
        #expect(bare.placeLine == nil)
    }
}

@Suite struct DetailTextTests {
    let us = Locale(identifier: "en_US")

    @Test func distanceFromNamedPlaceAndFromYou() {
        let quake = Quake(id: "x", magnitude: 3, time: 0, latitude: 34.0522, longitude: -118.2437)
        let facts = DetailFacts(quake: quake)
        let phoenix = DetailFacts.Origin(name: "Phoenix, AZ", latitude: 33.4484, longitude: -112.0740)
        let named = facts.distanceText(from: phoenix, unit: .miles, locale: us)
        #expect(named == "357 mi from Phoenix, AZ")
        let here = DetailFacts.Origin(latitude: 34.0522, longitude: -118.2437)
        let near = facts.distanceText(from: here, unit: .kilometers, locale: us)
        #expect(near == "0.0 km from you")
    }

    @Test func shareText() {
        #expect(DetailFacts(quake: SampleQuakes.quake("us7000u61t")).shareText == "M5.4 earthquake, 73 km ENE of Dingxi, China")
        let blast = Quake(id: "b", magnitude: 1.2, type: "quarry blast", time: 0, latitude: 0, longitude: 0, place: "3 km E of Town, CA")
        #expect(DetailFacts(quake: blast).shareText == "M1.2 quarry blast, 3 km E of Town, CA")
    }

    @Test func clocksShowEpicenterDeviceAndUTC() {
        let facts = DetailFacts(quake: SampleQuakes.small)
        let clocks = facts.clocks(deviceZone: TimeZone(identifier: "America/Phoenix")!, locale: us)
        #expect(clocks.map(\.offset) == ["UTC−8", "UTC−7", "UTC"])
        #expect(clocks[0].isApproximate == false)
        #expect(clocks[2].time.contains("12:48"))
        let approximate = DetailFacts(quake: Quake(id: "x", magnitude: 3, time: 0, latitude: 0, longitude: 120))
        let first = approximate.clocks(locale: us)[0]
        #expect(first.offsetText == "≈UTC+8")
        #expect(first.accessibilityText.contains("approximately UTC+8"))
    }

    @Test func updatedText() {
        let quake = Quake(id: "x", magnitude: 3, time: 0, updated: 3_600_000, latitude: 0, longitude: 0)
        let text = DetailFacts(quake: quake).updatedText(now: Date(timeIntervalSince1970: 7200), locale: us)
        #expect(text?.hasPrefix("Updated by USGS ") == true)
        #expect(DetailFacts(quake: Quake(id: "y", magnitude: 3, time: 0, latitude: 0, longitude: 0)).updatedText() == nil)
    }

    @Test func feltAndStatusText() {
        #expect(DetailFacts.feltText(29146, locale: us) == "29,146 reports")
        #expect(DetailFacts.feltText(1, locale: us) == "1 report")
        #expect(DetailFacts(quake: SampleQuakes.felt).statusText == "Reviewed by a seismologist")
        #expect(DetailFacts(quake: SampleQuakes.small).statusText == "Automatic")
    }

    @Test func networksAndDuplicates() {
        let felt = DetailFacts(quake: SampleQuakes.felt)
        #expect(felt.networkCodes == ["EW", "CI", "US", "AT"])
        #expect(felt.networksText == "4 networks")
        let dup = Quake(id: "ak0123", magnitude: 3, time: 0, net: "ak", latitude: 0, longitude: 0)
        #expect(DetailFacts.duplicateLine(dup) == "Also reported by AK (ak0123)")
    }

    @Test func factGridSkipsMissingValues() {
        let full = DetailFacts(quake: SampleQuakes.felt).facts(unit: .kilometers, locale: us)
        #expect(full.map(\.label) == ["Depth", "Status", "Significance", "Networks", "Event ID"])
        #expect(full[0].value == "13 km deep")
        let bare = DetailFacts(quake: Quake(id: "x", magnitude: 3, time: 0, latitude: 0, longitude: 0)).facts(unit: .miles, locale: us)
        #expect(bare.map(\.label) == ["Networks", "Event ID"])
    }

    @Test func measuredIntensityOnlyFromOne() {
        #expect(DetailFacts(quake: SampleQuakes.felt).showsMeasuredIntensity)
        #expect(!DetailFacts(quake: SampleQuakes.offshore).showsMeasuredIntensity)
        let faint = Quake(id: "x", magnitude: 3, time: 0, mmi: 0.7, latitude: 0, longitude: 0)
        #expect(!DetailFacts(quake: faint).showsMeasuredIntensity)
    }
}

@Suite struct DetailPagerTests {
    private func facts(alert: String?) -> DetailFacts {
        DetailFacts(quake: Quake(id: "x", magnitude: 6, time: 0, alert: alert, latitude: 0, longitude: 0))
    }

    @Test func readsUSGSLevelsInAnyCase() {
        #expect(facts(alert: "green").pagerAlert == .green)
        #expect(facts(alert: "Yellow").pagerAlert == .yellow)
        #expect(facts(alert: " ORANGE ").pagerAlert == .orange)
        #expect(facts(alert: "red").pagerAlert == .red)
    }

    @Test func noneOrUnknownShowsNothing() {
        #expect(facts(alert: nil).pagerAlert == nil)
        #expect(facts(alert: "").pagerAlert == nil)
        #expect(facts(alert: "purple").pagerAlert == nil)
    }

    @Test func everyLevelHasItsWordAndAnEstimate() {
        #expect(PagerAlert.allCases.map(\.word) == ["Green", "Yellow", "Orange", "Red"])
        for level in PagerAlert.allCases {
            #expect(level.meaning.hasPrefix("USGS estimates"))
            // The level is the higher of USGS's fatality and loss estimates, so it never claims both.
            #expect(!level.meaning.contains("and casualties"))
            // VoiceOver hears the word, not just a color.
            #expect(level.accessibilityText.contains(level.word))
            #expect(level.accessibilityText.contains(level.meaning))
        }
        #expect(PagerAlert.about.contains("not a warning"))
    }

    @Test func samplesDecodeTheirLevels() {
        #expect(DetailFacts(quake: SampleQuakes.quake("us7000u61t")).pagerAlert == .yellow)
        #expect(DetailFacts(quake: SampleQuakes.small).pagerAlert == nil)
    }
}
