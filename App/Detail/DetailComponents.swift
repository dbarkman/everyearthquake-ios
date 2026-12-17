import MapKit
import SwiftUI

/// A Detail section on `Palette.card`, with an optional serif title.
struct DetailCard<Content: View>: View {
    var title: LocalizedStringKey?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title)
                    .font(Typo.header)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        }
    }
}

/// A label on the leading edge and its value on the trailing edge; stacked at accessibility text sizes.
struct AdaptiveLine<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Palette.ink2)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            value
        }
    }
}

/// Six ticks, one per band, rising Micro to Major. Ticks up to this quake's band carry their band's fill; the
/// rest are outlined in `Palette.outline` (3:1), so filled and empty differ by shape as well as color.
struct SeverityLadder: View {
    let band: Band

    @ScaledMetric(relativeTo: .title) private var tickWidth: CGFloat = 10
    @ScaledMetric(relativeTo: .title) private var tickStep: CGFloat = 5

    var body: some View {
        HStack(alignment: .bottom, spacing: tickWidth / 2) {
            ForEach(Band.allCases) { tick in
                tickView(tick, filled: tick.rawValue < DetailFacts.ladderFillCount(for: band))
                    .frame(width: tickWidth, height: tickStep * CGFloat(tick.rawValue + 3))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Severity \(DetailFacts.ladderFillCount(for: band)) of \(Band.allCases.count), \(band.word)"))
    }

    @ViewBuilder private func tickView(_ tick: Band, filled: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: tickWidth / 3, style: .continuous)
        if filled {
            shape.fill(tick.fill).overlay {
                if tick.needsOutline { shape.strokeBorder(Palette.outline, lineWidth: 1) }
            }
        } else {
            shape.strokeBorder(Palette.outline, lineWidth: 1.5)
        }
    }
}

/// An intensity as an outlined Roman numeral in ink, with USGS's plain words and what the value measures.
struct IntensityRow: View {
    let intensity: Double
    let caption: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let roman = QuakeFormat.roman(intensity) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            let words = QuakeFormat.intensityWords(intensity) ?? ""
            layout {
                Text(roman)
                    .font(.system(.title, design: .serif).weight(.bold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Palette.outline, lineWidth: 1.5)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(words)
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                    Text(caption)
                        .font(Typo.caption)
                        .foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Intensity \(roman), \(words). \(caption)"))
        }
    }
}

/// USGS's PAGER level as a labeled fact: a swatch and the level's word (never color alone), what the level
/// means, and what PAGER is. The swatch is an SF Symbol, so it scales with the text.
struct PagerAlertFact: View {
    let alert: PagerAlert

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("USGS PAGER level")
                .font(Typo.caption)
                .foregroundStyle(Palette.ink2)
            Label {
                Text(alert.word)
                    .font(Typo.data.weight(.semibold))
                    .foregroundStyle(Palette.ink)
            } icon: {
                Image(systemName: "circle.fill")
                    .foregroundStyle(alert.swatch)
            }
            Text(alert.meaning)
                .font(.subheadline)
                .foregroundStyle(Palette.ink)
            Text(PagerAlert.about)
                .font(Typo.caption)
                .foregroundStyle(Palette.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(alert.accessibilityText))
    }
}

extension PagerAlert {
    var swatch: Color {
        switch self {
        case .green: Palette.pagerGreen
        case .yellow: Palette.pagerYellow
        case .orange: Palette.pagerOrange
        case .red: Palette.pagerRed
        }
    }
}

/// A small, still map centered on the epicenter with a band-colored marker that carries the numeral.
struct LocatorMap: View {
    let quake: Quake

    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 180

    private var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: quake.latitude, longitude: quake.longitude)
    }

    var body: some View {
        Map(position: .constant(.region(MKCoordinateRegion(center: coordinate,
                                                           latitudinalMeters: 2_000_000,
                                                           longitudinalMeters: 2_000_000))),
            interactionModes: []) {
            Annotation(quake.displayPlace, coordinate: coordinate, anchor: .center) {
                Text(QuakeFormat.magnitude(quake.magnitude))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(quake.band.text)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(quake.band.fill, in: Capsule())
                    .overlay { Capsule().strokeBorder(Palette.card, lineWidth: 2) }
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Map of the epicenter, \(quake.displayPlace)"))
    }
}

/// A full-width action row in the Actions card, at least 44 points tall.
struct ActionRowStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.body)
            .foregroundStyle(Palette.signal)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}

extension View {
    func actionRow() -> some View { modifier(ActionRowStyle()) }
}
