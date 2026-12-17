import SwiftUI

/// The Almanac palette. Each color is an asset in Shared/Colors.xcassets with designed light, dark and
/// Increase Contrast values, generated and contrast-checked by tools/palette.py. Use these, never raw colors.
enum Palette {
    /// App background ("paper" in light, deep ocean in dark).
    static let paper = Color("Paper")
    /// Cards, rows, unselected chips.
    static let card = Color("Card")
    /// Separators and card borders.
    static let hairline = Color("Hairline")
    /// Primary text.
    static let ink = Color("Ink")
    /// Secondary text, at least 4.5:1 on paper and card.
    static let ink2 = Color("Ink2")
    /// The only accent: links, buttons, the selected state, "you".
    static let signal = Color("Signal")
    /// Non-text marks that must reach 3:1: empty ladder ticks, the Micro chip outline, intensity outlines.
    static let outline = Color("Outline")
    /// USGS PAGER alert swatches, 3:1 on paper and card. Always shown beside the level's word.
    static let pagerGreen = Color("PagerGreen")
    static let pagerYellow = Color("PagerYellow")
    static let pagerOrange = Color("PagerOrange")
    static let pagerRed = Color("PagerRed")
}

/// Type roles. New York serif carries identity; SF Pro with tabular figures carries every number.
/// All roles scale with Dynamic Type.
enum Typo {
    /// Screen titles and the place title on Detail.
    static let title = Font.system(.largeTitle, design: .serif).weight(.semibold)
    /// Day headers in the feed and card titles.
    static let header = Font.system(.title3, design: .serif).weight(.semibold)
    /// Data text: times, depth, distances.
    static let data = Font.body.monospacedDigit()
    static let dataSmall = Font.subheadline.monospacedDigit()
    static let caption = Font.footnote
}
