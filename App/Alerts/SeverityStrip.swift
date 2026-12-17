import SwiftUI

/// The six bands side by side under the magnitude picker. Bands the threshold includes show their own chip;
/// bands it leaves out are struck through on a plain card with a dashed outline, so the cue never relies on
/// color. Restacks into a grid when the text is too large for one line. With `select`, each band is a button
/// that sets alerts to that band and stronger.
struct SeverityStrip: View {
    let threshold: Double
    var select: ((Band) -> Void)? = nil

    @ScaledMetric(relativeTo: .caption2) private var spacing: CGFloat = 4

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) {
                ForEach(Band.allCases) { chip($0) }
            }
            grid(columns: 3)
            grid(columns: 2)
            VStack(spacing: spacing) {
                ForEach(Band.allCases) { chip($0) }
            }
        }
        .padding(.vertical, spacing)
        .animation(.default, value: threshold)
        .modifier(StripAccessibility(threshold: threshold, interactive: select != nil))
    }

    @ViewBuilder private func chip(_ band: Band) -> some View {
        let included = AlertsLogic.includes(band, threshold: threshold)
        let label = StripChip(band: band, included: included)
        if let select {
            Button { select(band) } label: { label }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(band.word), \(band.rangeText)"))
                .accessibilityValue(included ? Text("On") : Text("Off"))
                .accessibilityHint(Text("Alerts for \(band.word) quakes and stronger"))
        } else {
            label
        }
    }

    private func grid(columns: Int) -> some View {
        let bands = Band.allCases
        let rows = stride(from: 0, to: bands.count, by: columns).map { Array(bands[$0..<min($0 + columns, bands.count)]) }
        return Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            ForEach(rows, id: \.first) { row in
                GridRow {
                    ForEach(row) { chip($0) }
                }
            }
        }
    }
}

/// A read-only strip reads as one sentence; a tappable one leaves each band its own button.
private struct StripAccessibility: ViewModifier {
    let threshold: Double
    let interactive: Bool

    func body(content: Content) -> some View {
        if interactive {
            content.accessibilityElement(children: .contain)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(AlertsLogic.stripAccessibilityLabel(threshold: threshold)))
        }
    }
}

private struct StripChip: View {
    let band: Band
    let included: Bool

    @ScaledMetric(relativeTo: .caption2) private var padding: CGFloat = 6
    @ScaledMetric(relativeTo: .caption2) private var radius: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        VStack(spacing: 1) {
            Text(AlertsLogic.stripRange(band))
                .font(.caption2.weight(.bold))
                .monospacedDigit()
            Text(band.word)
                .font(.caption2.weight(.semibold))
        }
        .strikethrough(!included)
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(included ? band.text : Palette.ink2)
        .padding(padding)
        .frame(maxWidth: .infinity)
        .background(included ? band.fill : Palette.card, in: shape)
        .contentShape(shape)
        .overlay {
            if !included {
                shape.strokeBorder(Palette.outline, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            } else if band.needsOutline {
                shape.strokeBorder(Palette.outline, lineWidth: 1)
            }
        }
    }
}

#Preview {
    List {
        SeverityStrip(threshold: 0)
        SeverityStrip(threshold: 3)
        SeverityStrip(threshold: 6)
    }
    .scrollContentBackground(.hidden)
    .background(Palette.paper)
}
