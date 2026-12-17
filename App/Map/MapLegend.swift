import SwiftUI

/// The floating legend: the six bands with their glyph, word and magnitude range, plus what the map is showing.
/// Collapses to a single "Legend" button; the choice is remembered.
struct MapLegend: View {
    let window: MapWindow
    /// How many quakes are plotted, or nil while none are loaded for `window`.
    let quakeCount: Int?

    @AppStorage("map.legendExpanded") private var isExpanded = true
    @ScaledMetric(relativeTo: .subheadline) private var glyphSize: CGFloat = 20
    @ScaledMetric private var minimumTarget: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if isExpanded {
                ViewThatFits(in: .vertical) {
                    card
                    ScrollView { card }
                        .scrollBounceBehavior(.basedOnSize)
                        .clipShape(.rect(cornerRadius: 16, style: .continuous))
                }
            } else {
                Button("Legend", systemImage: "list.bullet") { isExpanded = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(minHeight: minimumTarget)
                    .buttonStyle(.glass)
            }
        }
        .animation(.default, value: isExpanded)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Magnitude")
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                    Text(summary)
                        .font(Typo.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                Button("Hide Legend", systemImage: "chevron.down") { isExpanded = false }
                    .labelStyle(.iconOnly)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.signal)
                    .frame(minWidth: minimumTarget, minHeight: minimumTarget)
                    .contentShape(.rect)
            }
            ForEach(Band.allCases.reversed()) { band in
                HStack(spacing: 10) {
                    BandGlyph(band: band)
                        .frame(width: glyphSize, height: glyphSize)
                    Text(band.word)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    Text(band.rangeText)
                        .font(Typo.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.ink2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(band.word), magnitude \(band.rangeText)"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
        .background(Palette.card, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        }
    }

    private var summary: String {
        guard let quakeCount else { return window.legendNote }
        return String(localized: "\(window.legendNote) · \(quakeCount) quakes")
    }
}

#Preview {
    VStack(alignment: .leading) {
        MapLegend(window: .week, quakeCount: 312)
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    .background(Palette.paper)
}
