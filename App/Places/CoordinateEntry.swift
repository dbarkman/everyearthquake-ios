import Foundation

/// A point in decimal degrees.
struct Coordinate: Equatable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    /// "33.4484° N, 112.0740° W".
    var formatted: String { QuakeFormat.coordinates(latitude: latitude, longitude: longitude) }
}

/// Reads decimal degrees typed or pasted by a person: "-33.5", "33,5" (a decimal comma), "−112.07" (a real
/// minus), "33.4484° N, 112.0740° W" (as the app copies them), "lat: 33.4, lon: -112.1", "33.4 -112.1", or any of
/// these in a locale's own digits ("٣٣٫٤٥"). Degrees with minutes or seconds ("33°26'N") are not decimal degrees,
/// so they don't read. Pure, so tests pin every form. Ranges are checked by `CoordinateEntry`, not here.
enum CoordinateParser {
    enum Axis: Hashable, Sendable {
        case latitude, longitude

        var range: ClosedRange<Double> { self == .latitude ? -90...90 : -180...180 }

        /// The hemisphere letters this axis accepts, positive first.
        var hemispheres: (positive: Character, negative: Character) {
            self == .latitude ? ("N", "S") : ("E", "W")
        }
    }

    /// One number as written, with the hemisphere letter beside it, if any.
    private struct Reading {
        var value: Double
        var hemisphere: Character?

        /// The signed value: a south or west letter makes it negative.
        var signed: Double { hemisphere == "S" || hemisphere == "W" ? -abs(value) : value }

        func fits(_ axis: Axis) -> Bool {
            hemisphere.map { $0 == axis.hemispheres.positive || $0 == axis.hemispheres.negative } ?? true
        }
    }

    /// One value typed into a single field. Nil unless the text is exactly one number (with an optional sign and
    /// hemisphere letter for this axis). A trailing decimal point ("33.") reads as the whole number.
    static func value(_ text: String, axis: Axis) -> Double? {
        let text = normalized(text)
        let readings = text.contains(".") ? readings(text, decimals: ".") : readings(text, decimals: ".,")
        guard let readings, readings.count == 1, readings[0].fits(axis) else { return nil }
        return readings[0].signed
    }

    /// A latitude and longitude written together, latitude first unless hemisphere letters say otherwise.
    /// Nil unless the text holds exactly two numbers.
    static func pair(_ text: String) -> Coordinate? {
        let text = normalized(text)
        // With a decimal point anywhere, commas only separate. Without one, a comma is first read as a decimal
        // comma ("33,5 -112,2"), then as a separator ("33,-112").
        let attempts: [String] = text.contains(".") ? ["."] : [".,", "."]
        for decimals in attempts {
            if let readings = readings(text, decimals: decimals), readings.count == 2,
               let coordinate = assign(readings[0], readings[1]) {
                return coordinate
            }
        }
        return nil
    }

    /// True when text in `axis`'s field is a pasted pair rather than one value: it reads as two numbers and not
    /// as one, so a decimal comma being typed ("33,5") never splits.
    static func isPair(_ text: String, in axis: Axis) -> Bool {
        value(text, axis: axis) == nil && pair(text) != nil
    }

    // MARK: Internals

    /// Uppercased, with every decimal digit as an ASCII digit, Arabic punctuation as ASCII, direction marks removed,
    /// every minus and dash as "-", degree marks and the words "lat", "latitude", "lon", "long", "lng" and
    /// "longitude" removed, and ":" or "=" as spaces. Minute and second marks stay, so such text never reads.
    static func normalized(_ text: String) -> String {
        var text = String(text.uppercased().compactMap(asciiDigitOrSelf))
        for dash in ["−", "–", "—", "‒", "﹣", "－"] { text = text.replacingOccurrences(of: dash, with: "-") }
        for mark in ["°", "º", "˚"] { text = text.replacingOccurrences(of: mark, with: " ") }
        for separator in [":", "="] { text = text.replacingOccurrences(of: separator, with: " ") }
        text = text.replacingOccurrences(of: "LATITUDE|LONGITUDE|LAT|LONG|LON|LNG", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The left-to-right, right-to-left and Arabic letter marks some locales put around a number.
    private static let directionMarks: Set<Character> = ["\u{200E}", "\u{200F}", "\u{061C}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}"]

    /// A decimal digit in any script as its ASCII digit ("٣" → "3"), the Arabic decimal separator as ".", the Arabic
    /// comma and semicolon as "," and ";", nil for a direction mark, and anything else as it is.
    private static func asciiDigitOrSelf(_ character: Character) -> Character? {
        if directionMarks.contains(character) { return nil }
        if character == "\u{066B}" { return "." }
        if character == "\u{060C}" { return "," }
        if character == "\u{061B}" { return ";" }
        if !character.isASCII, character.unicodeScalars.count == 1,
           character.unicodeScalars.first?.properties.numericType == .decimal,
           let digit = character.wholeNumberValue, (0...9).contains(digit) {
            return Character(String(digit))
        }
        return character
    }

    /// Every number in `text`, or nil when anything but numbers, signs, hemisphere letters and separators
    /// (spaces, commas, semicolons, slashes) is left over. `decimals` lists the characters read as a decimal mark.
    private static func readings(_ text: String, decimals: String) -> [Reading]? {
        guard !text.isEmpty else { return nil }
        let mark = decimals == "." ? "\\." : "[.,]"
        let number = "(\\d+(?:\(mark)\\d*)?|\(mark)\\d+)"
        // A leading letter means letters come first ("N 33.4, W 112.1"); otherwise they follow ("33.4 N").
        let prefixed = text.first.map { "NSEW".contains($0) } ?? false
        let pattern = prefixed
            ? "([NSEW])\\s*([-+]?)\\s*\(number)"
            : "([-+]?)\\s*\(number)\\s*([NSEW])?"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var leftover = text
        var readings: [Reading] = []
        for match in matches {
            func group(_ index: Int) -> String? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : ns.substring(with: range)
            }
            let letter = prefixed ? group(1) : group(3)
            let sign = prefixed ? group(2) : group(1)
            guard let digits = (prefixed ? group(3) : group(2))?.replacingOccurrences(of: ",", with: "."),
                  let magnitude = Double(digits.hasSuffix(".") ? String(digits.dropLast()) : digits)
            else { return nil }
            readings.append(Reading(value: sign == "-" ? -magnitude : magnitude,
                                    hemisphere: letter?.first))
        }
        for match in matches.reversed() {
            leftover = (leftover as NSString).replacingCharacters(in: match.range, with: " ")
        }
        guard leftover.allSatisfy({ $0.isWhitespace || ",;/".contains($0) }) else { return nil }
        return readings
    }

    /// Puts two readings in latitude, longitude order by their hemisphere letters, else as written.
    private static func assign(_ first: Reading, _ second: Reading) -> Coordinate? {
        if first.fits(.latitude) && second.fits(.longitude) {
            // Both unlettered, or lettered the usual way round.
            return Coordinate(latitude: first.signed, longitude: second.signed)
        }
        if first.fits(.longitude) && second.fits(.latitude) {
            return Coordinate(latitude: second.signed, longitude: first.signed)
        }
        return nil
    }
}

/// The text of a latitude field and a longitude field, and what each says. Pure, so the coordinate entry view
/// only lays it out.
struct CoordinateEntry: Equatable, Sendable {
    var latitudeText = ""
    var longitudeText = ""

    enum FieldState: Equatable, Sendable {
        case empty
        /// Only a sign or a decimal mark so far ("-", ".", "-.").
        case incomplete
        case unreadable
        case outOfRange
        case valid(Double)
    }

    init(latitudeText: String = "", longitudeText: String = "") {
        self.latitudeText = latitudeText
        self.longitudeText = longitudeText
    }

    /// Fields filled with a coordinate, four decimals, a hyphen-minus for south and west.
    init(_ coordinate: Coordinate, locale: Locale = .current) {
        latitudeText = Self.text(coordinate.latitude, locale: locale)
        longitudeText = Self.text(coordinate.longitude, locale: locale)
    }

    func text(for axis: CoordinateParser.Axis) -> String {
        axis == .latitude ? latitudeText : longitudeText
    }

    mutating func setText(_ text: String, for axis: CoordinateParser.Axis) {
        if axis == .latitude { latitudeText = text } else { longitudeText = text }
    }

    func state(for axis: CoordinateParser.Axis) -> FieldState {
        let text = text(for: axis).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return .empty }
        if Self.isStartOfNumber(text) { return .incomplete }
        guard let value = CoordinateParser.value(text, axis: axis) else { return .unreadable }
        return axis.range.contains(value) ? .valid(value) : .outOfRange
    }

    /// True for the first keys of a number, before any digit: a sign, a decimal mark, or both.
    private static func isStartOfNumber(_ text: String) -> Bool {
        var rest = Substring(CoordinateParser.normalized(text))
        if rest.first == "-" || rest.first == "+" { rest = rest.dropFirst().drop(while: \.isWhitespace) }
        return rest.isEmpty || rest == "." || rest == ","
    }

    /// The point, once both fields hold a value in range.
    var coordinate: Coordinate? {
        guard case .valid(let latitude) = state(for: .latitude),
              case .valid(let longitude) = state(for: .longitude) else { return nil }
        return Coordinate(latitude: latitude, longitude: longitude)
    }

    /// What is wrong with a field, or nil when it is fine, empty or still being typed.
    func problem(for axis: CoordinateParser.Axis, locale: Locale = .current) -> String? {
        switch (state(for: axis), axis) {
        case (.unreadable, .latitude):
            let example = 33.45.formatted(.number.locale(locale))
            return String(localized: "Enter the latitude in decimal degrees, such as \(example).")
        case (.unreadable, .longitude):
            let example = (-112.07).formatted(.number.locale(locale))
            return String(localized: "Enter the longitude in decimal degrees, such as \(example).")
        case (.outOfRange, .latitude):
            return String(localized: "Latitude runs from −90 (south) to 90 (north).")
        case (.outOfRange, .longitude):
            return String(localized: "Longitude runs from −180 (west) to 180 (east).")
        default:
            return nil
        }
    }

    /// When `axis`'s field holds a pasted pair ("33.45, -112.07"), spreads it over both fields and returns true.
    @discardableResult
    mutating func spreadPair(from axis: CoordinateParser.Axis, locale: Locale = .current) -> Bool {
        let text = text(for: axis)
        guard CoordinateParser.isPair(text, in: axis), let pair = CoordinateParser.pair(text) else { return false }
        self = CoordinateEntry(pair, locale: locale)
        return true
    }

    /// Flips a field between positive and negative, since the decimal keypad has no minus key. A hemisphere
    /// letter, when the field has one, swaps instead ("33 N" becomes "33 S").
    mutating func toggleSign(_ axis: CoordinateParser.Axis) {
        var text = text(for: axis).trimmingCharacters(in: .whitespaces)
        let (positive, negative) = axis.hemispheres
        let letters = text.filter(\.isLetter)
        if letters.count == 1, let letter = letters.uppercased().first, letter == positive || letter == negative,
           let index = text.firstIndex(where: \.isLetter) {
            text.replaceSubrange(index...index, with: String(letter == positive ? negative : positive))
        } else if let first = text.first, first == "-" || first == "−" {
            text.removeFirst()
        } else if text.first == "+" {
            text = "-" + text.dropFirst()
        } else {
            text = "-" + text
        }
        setText(text, for: axis)
    }

    /// "33.4484", "-112.074" in the locale's decimal mark, without grouping.
    private static func text(_ value: Double, locale: Locale) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)).grouping(.never).locale(locale))
    }
}
