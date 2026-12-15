import SwiftUI

/// One quake on the map: a band glyph sized by magnitude, with a signal ring when selected. Scales in once when
/// it first appears (a fade under Reduce Motion). Its tap target is at least 44 points.
struct QuakeMarker: View {
    let quake: Quake
    let isSelected: Bool
    let action: () -> Void

    @ScaledMetric(relativeTo: .caption) private var baseDiameter: CGFloat = 9
    @ScaledMetric(relativeTo: .caption) private var shapeMinimum: CGFloat = 22
    @ScaledMetric(relativeTo: .caption) private var ringWidth: CGFloat = 3
    @ScaledMetric private var minimumTarget: CGFloat = 44

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    var body: some View {
        let diameter = MapGeometry.markerDiameter(
            magnitude: quake.magnitude,
            base: baseDiameter,
            minimum: differentiateWithoutColor ? shapeMinimum : 0
        )
        Button(action: action) {
            BandGlyph(band: quake.band)
                .frame(width: diameter, height: diameter)
                .padding(ringWidth * 1.5)
                .overlay {
                    Circle()
                        .strokeBorder(Palette.signal, lineWidth: ringWidth)
                        .opacity(isSelected ? 1 : 0)
                }
                .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.2)
                .opacity(hasAppeared ? 1 : 0)
                .frame(minWidth: minimumTarget, minHeight: minimumTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .animation(.default, value: isSelected)
        .animation(.default, value: hasAppeared)
        .onAppear { hasAppeared = true }
        .accessibilityLabel(Text(MapText.markerLabel(quake)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
