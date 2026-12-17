import SwiftUI

/// Hour / Day / Week / Month. Stacks vertically at accessibility text sizes.
struct WindowChips: View {
    @Binding var selection: RecentWindow

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var minTarget: CGFloat = 44

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            ForEach(RecentWindow.allCases) { window in
                let selected = window == selection
                Button {
                    selection = window
                } label: {
                    Text(window.chipLabel)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(selected ? Palette.card : Palette.ink)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: minTarget)
                        .background(selected ? Palette.signal : Palette.card, in: Capsule())
                        .overlay {
                            if !selected { Capsule().strokeBorder(Palette.hairline, lineWidth: 1) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(window.accessibilityName))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.default, value: selection)
    }
}

/// How many quakes fall in each band, as small labeled chips that double as the color legend. Tapping a chip
/// lists only that band; tapping it again, or Clear in the heading, lists every band.
struct BandSummaryRow: View {
    let counts: [BandCount]
    let window: RecentWindow
    let selected: Band?
    let select: (Band?) -> Void

    @ScaledMetric(relativeTo: .caption) private var minTarget: CGFloat = 44

    /// The counts, plus the chosen band at 0 when the window has none, so it can still be turned off.
    private var shown: [BandCount] {
        guard let selected, !counts.contains(where: { $0.band == selected }) else { return counts }
        return (counts + [BandCount(band: selected, count: 0)]).sorted { $0.band < $1.band }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(window.countsTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.ink2)
                    .accessibilityLabel(Text("Band counts, \(window.countsTitle)"))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if selected != nil {
                    Button {
                        select(nil)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark")
                            Text("Clear")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.signal)
                        .frame(minHeight: minTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Clear band filter"))
                    .accessibilityHint(Text("Shows quakes of every band"))
                    .transition(.opacity)
                }
            }
            .frame(minHeight: minTarget)
            FlowLayout(spacing: 6) {
                ForEach(shown) { item in
                    chip(item)
                }
            }
        }
        .animation(.default, value: selected)
        .animation(.default, value: counts)
    }

    private func chip(_ item: BandCount) -> some View {
        let isSelected = item.band == selected
        let dimmed = selected != nil && !isSelected
        return Button {
            select(isSelected ? nil : item.band)
        } label: {
            HStack(spacing: 4) {
                Text(item.band.word)
                Text(item.count, format: .number)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(item.count)))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(item.band.text)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(item.band.fill, in: Capsule())
            .overlay {
                if isSelected {
                    Capsule().strokeBorder(Palette.ink, lineWidth: 2)
                } else if item.band.needsOutline {
                    Capsule().strokeBorder(Palette.outline, lineWidth: 1)
                }
            }
            .opacity(dimmed ? 0.4 : 1)
            .frame(minHeight: minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(item.band.word), \(item.count) quakes"))
        .accessibilityHint(isSelected
            ? Text("Shows quakes of every band")
            : Text("Shows only \(item.band.word) quakes"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The strongest quake in the window (in the chosen band, when one is on). Tapping opens it.
struct StrongestCard: View {
    let entry: MergedQuake
    let window: RecentWindow
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var quake: Quake { entry.primary }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        Button(action: open) {
            layout {
                BandChip(magnitude: quake.magnitude)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Strongest \(window.phrase)")
                        .font(Typo.caption.weight(.semibold))
                        .foregroundStyle(Palette.ink2)
                    Text(quake.displayPlace)
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(QuakeFormat.epicenterTime(quake))
                        .font(Typo.dataSmall)
                        .foregroundStyle(Palette.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.ink2)
                }
            }
            .padding(12)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityText))
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        [
            String(localized: "Strongest \(window.phrase)"),
            String(localized: "Magnitude \(QuakeFormat.magnitude(quake.magnitude)), \(quake.band.word)"),
            quake.displayPlace,
            String(localized: "\(QuakeFormat.epicenterTime(quake)) local time"),
        ].joined(separator: ". ")
    }
}

/// Lays children out left to right, wrapping onto new lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, maxWidth: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
