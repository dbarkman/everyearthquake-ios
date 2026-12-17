import SwiftUI

/// The magnitude chip: the numeral and the band word on the band's fill. Never color alone.
struct BandChip: View {
    enum Size { case row, large }

    let magnitude: Double?
    var size: Size = .row

    @ScaledMetric(relativeTo: .title3) private var rowMinWidth: CGFloat = 64
    @ScaledMetric(relativeTo: .largeTitle) private var largeMinWidth: CGFloat = 96

    private var band: Band { Band(magnitude: magnitude) }

    var body: some View {
        VStack(spacing: 0) {
            Text(QuakeFormat.magnitude(magnitude))
                .font(size == .row ? Font.title3.weight(.bold) : Font.largeTitle.weight(.bold))
                .monospacedDigit()
            Text(band.word)
                .font(size == .row ? .caption2.weight(.semibold) : .footnote.weight(.semibold))
                .textCase(.uppercase)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(band.text)
        .padding(.vertical, size == .row ? 6 : 10)
        .padding(.horizontal, size == .row ? 8 : 14)
        .frame(minWidth: size == .row ? rowMinWidth : largeMinWidth)
        .background(band.fill, in: RoundedRectangle(cornerRadius: size == .row ? 10 : 16, style: .continuous))
        .overlay {
            if band.needsOutline {
                RoundedRectangle(cornerRadius: size == .row ? 10 : 16, style: .continuous)
                    .strokeBorder(Palette.outline, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Magnitude \(QuakeFormat.magnitude(magnitude)), \(band.word)"))
    }
}

#Preview {
    HStack {
        ForEach([1.2, 3.4, 4.5, 5.1, 6.3, 7.8], id: \.self) { BandChip(magnitude: $0) }
    }
    .padding()
    .background(Palette.paper)
}
