import SwiftUI

/// A band's map mark: a disc in the band's fill, edged in the card color (the Micro disc in the 3:1 outline) so
/// it separates from the map. Under Differentiate Without Color it also carries the band's shape, drawn in the
/// band's text color: Micro a dot, Minor a ring, Light a ring with a dot, Moderate a double ring, Strong a heavy
/// double ring and Major a filled diamond. Decorative: the view that shows it carries the label.
struct BandGlyph: View {
    let band: Band

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let rect = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
            let edge = min(max(side * 0.1, 1), 2.5)
            let disc = Path(ellipseIn: rect.insetBy(dx: edge / 2, dy: edge / 2))
            context.fill(disc, with: .color(band.fill))
            context.stroke(disc, with: .color(band.needsOutline ? Palette.outline : Palette.card), lineWidth: edge)
            guard differentiateWithoutColor else { return }
            Self.drawShape(for: band, in: &context, center: CGPoint(x: rect.midX, y: rect.midY), radius: side / 2 - edge)
        }
        .accessibilityHidden(true)
    }

    private static func drawShape(for band: Band, in context: inout GraphicsContext, center: CGPoint, radius r: CGFloat) {
        let mark = GraphicsContext.Shading.color(band.text)
        func circle(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
        switch band {
        case .micro:
            context.fill(circle(r * 0.32), with: mark)
        case .minor:
            context.stroke(circle(r * 0.55), with: mark, lineWidth: r * 0.18)
        case .light:
            context.stroke(circle(r * 0.6), with: mark, lineWidth: r * 0.15)
            context.fill(circle(r * 0.22), with: mark)
        case .moderate:
            context.stroke(circle(r * 0.64), with: mark, lineWidth: r * 0.12)
            context.stroke(circle(r * 0.3), with: mark, lineWidth: r * 0.12)
        case .strong:
            context.stroke(circle(r * 0.6), with: mark, lineWidth: r * 0.22)
            context.stroke(circle(r * 0.28), with: mark, lineWidth: r * 0.16)
        case .major:
            let d = r * 0.66
            var diamond = Path()
            diamond.move(to: CGPoint(x: center.x, y: center.y - d))
            diamond.addLine(to: CGPoint(x: center.x + d, y: center.y))
            diamond.addLine(to: CGPoint(x: center.x, y: center.y + d))
            diamond.addLine(to: CGPoint(x: center.x - d, y: center.y))
            diamond.closeSubpath()
            context.fill(diamond, with: mark)
        }
    }
}

#Preview {
    HStack { ForEach(Band.allCases) { BandGlyph(band: $0).frame(width: 32, height: 32) } }
    .padding()
    .background(Palette.paper)
}
