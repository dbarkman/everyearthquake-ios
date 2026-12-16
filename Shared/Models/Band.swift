import SwiftUI

/// The six severity bands, Micro to Major, using USGS's magnitude classes.
///
/// Every place a band shows carries the numeral and the word, never color alone. Fill lightness falls strictly
/// band to band in light mode and rises strictly in dark mode (checked by tools/palette.py). Red tones start at M5.
enum Band: Int, CaseIterable, Comparable, Sendable, Identifiable {
    case micro, minor, light, moderate, strong, major

    init(magnitude: Double?) {
        switch magnitude ?? 0 {
        case ..<3: self = .micro
        case ..<4: self = .minor
        case ..<5: self = .light
        case ..<6: self = .moderate
        case ..<7: self = .strong
        default: self = .major
        }
    }

    var id: Int { rawValue }

    static func < (lhs: Band, rhs: Band) -> Bool { lhs.rawValue < rhs.rawValue }

    /// "Micro", "Minor", "Light", "Moderate", "Strong", "Major".
    var word: String {
        switch self {
        case .micro: String(localized: "Micro")
        case .minor: String(localized: "Minor")
        case .light: String(localized: "Light")
        case .moderate: String(localized: "Moderate")
        case .strong: String(localized: "Strong")
        case .major: String(localized: "Major")
        }
    }

    /// The lowest magnitude in the band (Micro starts at 0).
    var lowerBound: Double { rawValue == 0 ? 0 : Double(rawValue + 2) }

    /// The magnitude the band stops below; nil for Major, which has no top.
    var upperBound: Double? { self == .major ? nil : Double(rawValue + 3) }

    /// "under 3", "3 to 3.9", …, "7 and up".
    var rangeText: String {
        switch self {
        case .micro: String(localized: "under 3")
        case .major: String(localized: "7 and up")
        default: String(localized: "\(Int(lowerBound)) to \(Int(lowerBound)).9")
        }
    }

    var fill: Color { Color("\(assetPrefix)Fill") }
    var text: Color { Color("\(assetPrefix)Text") }

    /// Micro's fill is close to the background, so it carries a 3:1 outline.
    var needsOutline: Bool { self == .micro }

    private var assetPrefix: String {
        switch self {
        case .micro: "Micro"
        case .minor: "Minor"
        case .light: "Light"
        case .moderate: "Moderate"
        case .strong: "Strong"
        case .major: "Major"
        }
    }
}

/// How many quakes fall in one band.
struct BandCount: Identifiable, Equatable, Sendable {
    let band: Band
    let count: Int

    var id: Band { band }
}
