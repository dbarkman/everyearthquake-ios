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
                .accessibilityLabel(Text("Last \(window.chipLabel.lowercased())"))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.default, value: selection)
    }
}

/// How many quakes fall in each band, as small labeled chips that double as the color legend.
struct BandSummaryRow: View {
    let counts: [BandCount]
    let window: RecentWindow
    /// More pages remain, so the counts cover only what has loaded.
    let partial: Bool

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(counts) { item in
                HStack(spacing: 4) {
                    Text(item.band.word)
                    Text(item.count, format: .number)
                        .monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(item.band.text)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(item.band.fill, in: Capsule())
                .overlay {
                    if item.band.needsOutline { Capsule().strokeBorder(Palette.outline, lineWidth: 1) }
                }
            }
            if partial {
                Text("so far")
                    .font(.caption)
                    .foregroundStyle(Palette.ink2)
                    .padding(.vertical, 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityText))
    }

    private var accessibilityText: String {
        let list = counts.map { "\($0.band.word) \($0.count)" }.joined(separator: ", ")
        let lead = partial
            ? String(localized: "Quakes loaded so far from \(window.phrase), by band")
            : String(localized: "Quakes in \(window.phrase), by band")
        return "\(lead): \(list)"
    }
}

/// The strongest quake in the window. Tapping opens it.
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
                    Text("Strongest in \(window.phrase)")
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
            String(localized: "Strongest in \(window.phrase)"),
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
