import SwiftUI
import WidgetKit

/// The widget's content for every family and state.
struct LatestQuakesView: View {
    let entry: LatestQuakesEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch entry.content {
            case .quakes(let quakes):
                if family == .systemSmall, let latest = quakes.first {
                    SmallQuakeView(quake: latest, now: entry.date)
                        .widgetURL(DeepLink.quake(id: latest.id).url)
                } else {
                    MediumQuakesView(header: LatestQuakesSelection.header(minMagnitude: entry.minMagnitude),
                                     quakes: quakes, now: entry.date)
                }
            case .empty:
                WidgetMessageView(header: header, message: LatestQuakesSelection.emptyText(minMagnitude: entry.minMagnitude),
                                  systemImage: nil)
            case .unreachable:
                WidgetMessageView(header: header, message: String(localized: "Can't reach Every Earthquake"),
                                  systemImage: "wifi.exclamationmark")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.default, value: entry.content)
        .containerBackground(for: .widget) { Palette.paper }
    }

    /// The medium header line; the small widget has no room for one.
    private var header: String? {
        family == .systemSmall ? nil : LatestQuakesSelection.header(minMagnitude: entry.minMagnitude)
    }
}

/// The latest quake: a large band block, the place and how long ago.
private struct SmallQuakeView: View {
    let quake: WidgetQuake
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetBandBlock(magnitude: quake.magnitude, style: .large)
            Spacer(minLength: 4)
            Text(quake.place)
                .font(.headline)
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(QuakeFormat.ago(quake.date, now: now))
                .font(Typo.caption)
                .monospacedDigit()
                .foregroundStyle(Palette.ink2)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LatestQuakesSelection.accessibilityText(quake, now: now)))
    }
}

/// A header line and the latest three quakes, each opening its own Detail.
private struct MediumQuakesView: View {
    let header: String
    let quakes: [WidgetQuake]
    let now: Date

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Accessibility text sizes leave room for two rows.
    private var shown: ArraySlice<WidgetQuake> { quakes.prefix(typeSize.isAccessibilitySize ? 2 : LatestQuakesSelection.shownCount) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(text: header)
            ForEach(shown) { quake in
                Link(destination: DeepLink.quake(id: quake.id).url) {
                    MediumQuakeRow(quake: quake, now: now)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct MediumQuakeRow: View {
    let quake: WidgetQuake
    let now: Date

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 10) {
            WidgetBandBlock(magnitude: quake.magnitude, style: .compact)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            layout {
                Text(quake.place)
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(QuakeFormat.ago(quake.date, now: now))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink2)
                    .lineLimit(1)
            }
        }
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LatestQuakesSelection.accessibilityText(quake, now: now)))
    }
}

/// The empty and unreachable states, under the medium header when there is one.
private struct WidgetMessageView: View {
    let header: String?
    let message: String
    let systemImage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header { WidgetHeader(text: header) }
            Spacer(minLength: 0)
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(Palette.ink2)
                    .accessibilityHidden(true)
            }
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

private struct WidgetHeader: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(.subheadline, design: .serif).weight(.semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The widget's magnitude block: numeral and band word, on the band's fill in full color. In tinted and
/// clear Home Screens the fill gives way to an outline, and the numeral and word still carry the band.
private struct WidgetBandBlock: View {
    enum Style { case large, compact }

    let magnitude: Double?
    let style: Style

    @Environment(\.widgetRenderingMode) private var renderingMode
    @ScaledMetric(relativeTo: .title) private var largeMinWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .caption2) private var compactMinWidth: CGFloat = 104

    private var band: Band { Band(magnitude: magnitude) }
    private var fullColor: Bool { renderingMode == .fullColor }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: style == .large ? 14 : 8, style: .continuous) }

    var body: some View {
        content
            .foregroundStyle(fullColor ? band.text : Palette.ink)
            .padding(.vertical, style == .large ? 8 : 3)
            .padding(.horizontal, style == .large ? 12 : 6)
            .frame(minWidth: style == .large ? largeMinWidth : compactMinWidth)
            .background {
                if fullColor { shape.fill(band.fill) }
            }
            .overlay {
                if !fullColor || band.needsOutline { shape.strokeBorder(Palette.outline, lineWidth: 1) }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        let numeral = Text(QuakeFormat.magnitude(magnitude)).monospacedDigit()
        let word = Text(band.word).textCase(.uppercase)
        switch style {
        case .large:
            VStack(alignment: .leading, spacing: 0) {
                numeral.font(.title.weight(.bold)).widgetAccentable()
                word.font(.caption2.weight(.semibold))
            }
            .lineLimit(1)
        case .compact:
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                numeral.font(.subheadline.weight(.bold)).widgetAccentable()
                word.font(.caption2.weight(.semibold))
                    .minimumScaleFactor(0.8)
            }
            .lineLimit(1)
        }
    }
}
