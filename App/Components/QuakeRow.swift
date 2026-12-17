import SwiftUI

/// The Almanac feed row: chip, place, local time at the epicenter with day and offset, depth, how long ago,
/// and how many network reports were merged into it. Restacks at accessibility text sizes.
struct QuakeRow: View {
    let entry: MergedQuake
    var units: DistanceUnit = SharedSettings.units
    /// Shown instead of "how long ago" when the list isn't sorted by time.
    var showsDate = false

    @Environment(\.dynamicTypeSize) private var typeSize

    private var quake: Quake { entry.primary }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            BandChip(magnitude: quake.magnitude)
            VStack(alignment: .leading, spacing: 3) {
                Text(quake.displayPlace)
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(QuakeFormat.epicenterTime(quake))
                    .font(Typo.dataSmall)
                    .foregroundStyle(Palette.ink2)
                Text(detailLine)
                    .font(Typo.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityText))
    }

    private var detailLine: String {
        var parts: [String] = []
        if let depth = QuakeFormat.depth(quake.depth, unit: units) { parts.append(depth) }
        if showsDate {
            parts.append(QuakeFormat.fullTime(quake.date, zone: .current))
        } else {
            parts.append(QuakeFormat.ago(quake.date))
        }
        if entry.reportCount > 1 { parts.append(String(localized: "\(entry.reportCount) reports")) }
        if quake.type != "earthquake" { parts.append(quake.type.capitalized) }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [
            String(localized: "Magnitude \(QuakeFormat.magnitude(quake.magnitude)), \(quake.band.word)"),
            quake.displayPlace,
            String(localized: "\(QuakeFormat.epicenterTime(quake)) local time"),
        ]
        parts.append(detailLine)
        return parts.joined(separator: ". ")
    }
}
