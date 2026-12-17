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
        // The widget is a fixed canvas: past the first accessibility size nothing useful fits, even one row.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(.default, value: entry.content)
        .containerBackground(for: .widget) { Palette.paper }
    }

    /// The medium header line; the small widget has no room for one.
    private var header: String? {
        family == .systemSmall ? nil : LatestQuakesSelection.header(minMagnitude: entry.minMagnitude)
    }
}

/// The latest quake: a large band block, the place and how long ago. When larger text or a smaller widget
/// leaves no room for the large block, the one-line block takes its place, so "how long ago" never clips.
private struct SmallQuakeView: View {
    let quake: WidgetQuake
    let now: Date

    var body: some View {
        ViewThatFits(in: .vertical) {
            layout(block: .large)
            layout(block: .compact)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LatestQuakesSelection.accessibilityText(quake, now: now)))
    }

    private func layout(block: WidgetBandBlock.Style) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetBandBlock(magnitude: quake.magnitude, style: block, alignsWidth: block == .large)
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
    }
}

/// A header line and the latest three quakes, each opening its own Detail.
private struct MediumQuakesView: View {
    let header: String
    let quakes: [WidgetQuake]
    let now: Date

    var body: some View {
        // As many rows as the widget's height and the text size allow: three, then two, then one.
        ViewThatFits(in: .vertical) {
            rows(LatestQuakesSelection.shownCount)
            rows(LatestQuakesSelection.shownCount - 1)
            rows(1)
        }
    }

    private func rows(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(text: header)
            ForEach(quakes.prefix(count)) { quake in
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
    /// The least width the place gets beside "how long ago" before the two stack.
    @ScaledMetric(relativeTo: .subheadline) private var placeMinWidth: CGFloat = 110

    var body: some View {
        HStack(spacing: 10) {
            WidgetBandBlock(magnitude: quake.magnitude, style: .compact, alignsWidth: !typeSize.isAccessibilitySize)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    place.frame(minWidth: placeMinWidth, idealWidth: placeMinWidth, maxWidth: .infinity, alignment: .leading)
                    ago.fixedSize()
                }
                VStack(alignment: .leading, spacing: 0) {
                    place.frame(maxWidth: .infinity, alignment: .leading)
                    ago
                }
            }
        }
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LatestQuakesSelection.accessibilityText(quake, now: now)))
    }

    private var place: some View {
        Text(quake.place)
            .font(.subheadline)
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
    }

    private var ago: some View {
        Text(QuakeFormat.ago(quake.date, now: now))
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Palette.ink2)
            .lineLimit(1)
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
    /// Pads to the widest band so the places line up from row to row. Off at accessibility sizes, where the
    /// padding would take the row's whole width.
    var alignsWidth = true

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
            .frame(minWidth: alignsWidth ? (style == .large ? largeMinWidth : compactMinWidth) : nil)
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
