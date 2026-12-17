import Foundation
import Testing
@testable import EveryEarthquake

@Suite struct CoordinateParserTests {
    @Test(arguments: [
        ("33.45", 33.45), ("-33.45", -33.45), ("−33.45", -33.45), ("+33.45", 33.45), ("33,45", 33.45),
        ("33", 33), ("33.", 33), (".5", 0.5), (" 33.45 ", 33.45), ("33.45 S", -33.45), ("33.45° N", 33.45),
        ("S 33.45", -33.45), ("lat: 33.45", 33.45),
    ] as [(String, Double)])
    func singleLatitudes(text: String, expected: Double) {
        #expect(CoordinateParser.value(text, axis: .latitude) == expected)
    }

    @Test func singleValuesRejectWhatIsNotOneNumber() {
        #expect(CoordinateParser.value("", axis: .latitude) == nil)
        #expect(CoordinateParser.value("abc", axis: .latitude) == nil)
        #expect(CoordinateParser.value("33.4x", axis: .latitude) == nil)
        #expect(CoordinateParser.value("33.4.5", axis: .latitude) == nil)
        #expect(CoordinateParser.value("33, -112", axis: .latitude) == nil)
        // A longitude letter in the latitude field, and the other way round.
        #expect(CoordinateParser.value("33 E", axis: .latitude) == nil)
        #expect(CoordinateParser.value("112 N", axis: .longitude) == nil)
        #expect(CoordinateParser.value("112.07 W", axis: .longitude) == -112.07)
    }

    @Test(arguments: [
        ("33.45, -112.07", 33.45, -112.07),
        ("33.45,-112.07", 33.45, -112.07),
        ("33.45 -112.07", 33.45, -112.07),
        ("33.45; -112.07", 33.45, -112.07),
        ("33.45 / -112.07", 33.45, -112.07),
        ("33,45 -112,07", 33.45, -112.07),
        ("33,45; -112,07", 33.45, -112.07),
        ("33,-112", 33, -112),
        ("33, 112", 33, 112),
        ("33.4484° N, 112.0740° W", 33.4484, -112.074),
        ("112.0740° W, 33.4484° N", 33.4484, -112.074),
        ("N 33.4484, W 112.0740", 33.4484, -112.074),
        ("lat: 33.45, lon: -112.07", 33.45, -112.07),
        ("Latitude 33.45 Longitude −112.07", 33.45, -112.07),
    ] as [(String, Double, Double)])
    func pairs(text: String, latitude: Double, longitude: Double) {
        #expect(CoordinateParser.pair(text) == Coordinate(latitude: latitude, longitude: longitude))
    }

    @Test func pairsNeedExactlyTwoNumbers() {
        #expect(CoordinateParser.pair("33.45") == nil)
        #expect(CoordinateParser.pair("1, 2, 3") == nil)
        #expect(CoordinateParser.pair("33 N, 34 S") == nil)
        #expect(CoordinateParser.pair("33.4 hello -112") == nil)
    }

    @Test func aDecimalCommaBeingTypedIsNotAPair() {
        #expect(!CoordinateParser.isPair("33,5", in: .latitude))
        #expect(!CoordinateParser.isPair("-33,", in: .latitude))
        #expect(!CoordinateParser.isPair("33.5 S", in: .latitude))
        #expect(CoordinateParser.isPair("33,-112", in: .latitude))
        #expect(CoordinateParser.isPair("33.45, -112.07", in: .longitude))
    }
}

@Suite struct CoordinateEntryTests {
    private let en = Locale(identifier: "en_US")

    @Test func bothFieldsInRangeMakeACoordinate() {
        let entry = CoordinateEntry(latitudeText: "33.45", longitudeText: "-112.07")
        #expect(entry.coordinate == Coordinate(latitude: 33.45, longitude: -112.07))
        #expect(entry.problem(for: .latitude, locale: en) == nil)
        #expect(entry.problem(for: .longitude, locale: en) == nil)
    }

    @Test func rangeEdgesAreInclusive() {
        #expect(CoordinateEntry(latitudeText: "-90", longitudeText: "180").coordinate == Coordinate(latitude: -90, longitude: 180))
        #expect(CoordinateEntry(latitudeText: "90", longitudeText: "-180").coordinate != nil)
    }

    @Test func outOfRangeSaysTheRange() {
        let entry = CoordinateEntry(latitudeText: "91", longitudeText: "-180.5")
        #expect(entry.state(for: .latitude) == .outOfRange)
        #expect(entry.state(for: .longitude) == .outOfRange)
        #expect(entry.coordinate == nil)
        #expect(entry.problem(for: .latitude, locale: en)?.contains("90") == true)
        #expect(entry.problem(for: .longitude, locale: en)?.contains("180") == true)
    }

    @Test func emptyOrJustASignIsNotAnError() {
        let entry = CoordinateEntry(latitudeText: "", longitudeText: "-")
        #expect(entry.state(for: .latitude) == .empty)
        #expect(entry.state(for: .longitude) == .incomplete)
        #expect(entry.problem(for: .latitude, locale: en) == nil)
        #expect(entry.problem(for: .longitude, locale: en) == nil)
        #expect(entry.coordinate == nil)
    }

    @Test func unreadableGivesAnExample() {
        let entry = CoordinateEntry(latitudeText: "abc", longitudeText: "1.2.3")
        #expect(entry.state(for: .latitude) == .unreadable)
        #expect(entry.problem(for: .latitude, locale: en)?.contains("33.45") == true)
        #expect(entry.problem(for: .longitude, locale: en)?.contains("-112.07") == true)
        #expect(entry.problem(for: .latitude, locale: Locale(identifier: "de_DE"))?.contains("33,45") == true)
    }

    @Test func aPastedPairSpreadsOverBothFields() {
        var entry = CoordinateEntry(latitudeText: "", longitudeText: "33.4484° N, 112.0740° W")
        let spread = entry.spreadPair(from: .longitude, locale: en)
        #expect(spread)
        #expect(entry.latitudeText == "33.4484")
        #expect(entry.longitudeText == "-112.074")
        #expect(entry.coordinate == Coordinate(latitude: 33.4484, longitude: -112.074))

        var typing = CoordinateEntry(latitudeText: "33,5")
        let split = typing.spreadPair(from: .latitude, locale: en)
        #expect(!split)
        #expect(typing.latitudeText == "33,5")
    }

    @Test func signToggles() {
        var entry = CoordinateEntry(latitudeText: "33.4", longitudeText: "−112")
        entry.toggleSign(.latitude)
        #expect(entry.latitudeText == "-33.4")
        entry.toggleSign(.latitude)
        #expect(entry.latitudeText == "33.4")
        entry.toggleSign(.longitude)
        #expect(entry.longitudeText == "112")

        var empty = CoordinateEntry()
        empty.toggleSign(.latitude)
        #expect(empty.latitudeText == "-")
        #expect(empty.state(for: .latitude) == .incomplete)

        var lettered = CoordinateEntry(latitudeText: "33 n", longitudeText: "112 W")
        lettered.toggleSign(.latitude)
        lettered.toggleSign(.longitude)
        #expect(lettered.latitudeText == "33 S")
        #expect(lettered.longitudeText == "112 E")
        #expect(lettered.coordinate == Coordinate(latitude: -33, longitude: 112))
    }

    @Test func prefillUsesTheLocalesDecimalMark() {
        let coordinate = Coordinate(latitude: -33.86882, longitude: 151.20929)
        let entry = CoordinateEntry(coordinate, locale: Locale(identifier: "fr_FR"))
        #expect(entry.latitudeText == "-33,8688")
        #expect(entry.longitudeText == "151,2093")
        #expect(entry.coordinate == Coordinate(latitude: -33.8688, longitude: 151.2093))
    }

    @Test(arguments: ["ar_SA", "en_SA@numbers=arab", "he_IL", "fa_IR"])
    func prefillInALocalesOwnDigitsReadsBack(identifier: String) {
        let coordinate = Coordinate(latitude: 33.4484, longitude: -112.074)
        let locale = Locale(identifier: identifier)
        let entry = CoordinateEntry(coordinate, locale: locale)
        #expect(entry.coordinate == coordinate)
        // The examples the app suggests read too.
        var example = CoordinateEntry(latitudeText: 33.45.formatted(.number.locale(locale)),
                                      longitudeText: (-112.07).formatted(.number.locale(locale)))
        #expect(example.coordinate == Coordinate(latitude: 33.45, longitude: -112.07))
        // A pasted pair spreads into the locale's digits and still reads.
        example = CoordinateEntry(latitudeText: "33.45, -112.07")
        let spread = example.spreadPair(from: .latitude, locale: locale)
        #expect(spread)
        #expect(example.coordinate == Coordinate(latitude: 33.45, longitude: -112.07))
    }

    @Test func arabicIndicDigitsAndMarksRead() {
        #expect(CoordinateParser.value("\u{061C}-١١٢٫٠٧٤", axis: .longitude) == -112.074)
        #expect(CoordinateParser.value("\u{200E}-33.45", axis: .latitude) == -33.45)
        #expect(CoordinateParser.value("۳۳٫۴۵", axis: .latitude) == 33.45)
        #expect(CoordinateParser.pair("٣٣٫٤٥، -١١٢٫٠٧") == Coordinate(latitude: 33.45, longitude: -112.07))
        #expect(CoordinateParser.pair("٣٣٫٤٥, -١١٢٫٠٧") == Coordinate(latitude: 33.45, longitude: -112.07))
    }

    @Test func degreesAndMinutesAreNotRead() {
        #expect(CoordinateParser.value("33°26'N", axis: .latitude) == nil)
        #expect(CoordinateParser.value("33°26′N", axis: .latitude) == nil)
        #expect(CoordinateParser.pair("33°26'N") == nil)
        #expect(CoordinateParser.pair("33°26'N 112°4'W") == nil)
        var entry = CoordinateEntry(latitudeText: "33°26'N")
        let spread = entry.spreadPair(from: .latitude, locale: en)
        #expect(!spread)
        #expect(entry.state(for: .latitude) == .unreadable)
        #expect(entry.problem(for: .latitude, locale: en)?.contains("decimal degrees") == true)
    }

    @Test(arguments: [".", ",", "-.", "-,", "+.", "−.", " - . "])
    func aDecimalMarkBeforeAnyDigitIsStillBeingTyped(text: String) {
        let entry = CoordinateEntry(latitudeText: text)
        #expect(entry.state(for: .latitude) == .incomplete)
        #expect(entry.problem(for: .latitude, locale: en) == nil)
    }

    @Test func formattedMatchesTheAppsCoordinates() {
        #expect(Coordinate(latitude: 33.4484, longitude: -112.074).formatted == "33.4484° N, 112.0740° W")
    }
}
