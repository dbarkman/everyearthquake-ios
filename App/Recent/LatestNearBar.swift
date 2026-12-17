import SwiftUI

/// The floating "Latest near" bar pinned under the feed. Tapping opens the quake.
struct LatestNearBar: View {
    let latest: RecentModel.LatestNear
    let open: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var minTarget: CGFloat = 44

    private var quake: Quake { latest.quake }

    private var placeName: String { latest.placeName ?? String(localized: "you") }

    var body: some View {
        // "3 hr ago" stays current while the bar is on screen.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Button(action: open) {
                HStack(spacing: 8) {
                    Image(systemName: "location.fill")
                        .foregroundStyle(Palette.signal)
                        .accessibilityHidden(true)
                    Text(line(now: context.date))
                        .font(Typo.dataSmall)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.ink2)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: minTarget)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(accessibilityText(now: context.date)))
            .accessibilityAddTraits(.isButton)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    /// "Latest near Phoenix, AZ · M2.1 Micro · 3 hr ago".
    private func line(now: Date) -> String {
        let magnitude = "\(QuakeFormat.magnitudeLabel(quake.magnitude)) \(quake.band.word)"
        return String(localized: "Latest near \(placeName) · \(magnitude) · \(QuakeFormat.ago(quake.date, now: now))")
    }

    private func accessibilityText(now: Date) -> String {
        [
            String(localized: "Latest quake near \(placeName)"),
            String(localized: "Magnitude \(QuakeFormat.magnitude(quake.magnitude)), \(quake.band.word)"),
            quake.displayPlace,
            QuakeFormat.ago(quake.date, now: now),
        ].joined(separator: ". ")
    }
}
