import SwiftUI
import UIKit

/// One quake: the hero chip and severity ladder, the place, three clocks, the distance from the person, a
/// locator, felt reports and intensity, the facts (with USGS's PAGER level when it has one), and the USGS links. Reports what USGS has published; it is
/// never a warning.
struct QuakeDetailView: View {
    let quake: Quake
    /// The id the person opened when USGS has merged it into `quake` (shown as a note), else nil.
    var mergedFromID: String? = nil
    /// Other network reports folded into this quake in the feed.
    var duplicates: [Quake] = []
    var openedFromAlert = false

    @State private var copied = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var facts: DetailFacts { DetailFacts(quake: quake) }

    /// The alert place when the person has one, else the last fix iOS already holds. Never asks for location.
    private var distanceText: String? {
        let origin: DetailFacts.Origin
        if let place = AlertsStore.shared.prefs.place {
            origin = .init(name: place.name, latitude: place.latitude, longitude: place.longitude)
        } else if let location = OneShotLocation.shared.cachedLocation {
            origin = .init(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        } else {
            return nil
        }
        return facts.distanceText(from: origin, unit: SharedSettings.units)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                hero
                if let mergedFromID { mergedNote(mergedFromID) }
                if quake.hasTsunamiFlag { tsunamiNote }
                clocks
                DetailCard { LocatorMap(quake: quake) }
                feltCard
                if facts.showsMeasuredIntensity, let mmi = quake.mmi { measuredIntensityCard(mmi) }
                factsCard
                actionsCard
            }
            .padding()
            .animation(.default, value: copied)
            .animation(.default, value: distanceText)
        }
        .background(Palette.paper)
        .navigationTitle(facts.navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
        .sensoryFeedback(.success, trigger: copied) { _, isCopied in isCopied }
        .reviewPromptOnExit(openedFromAlert: openedFromAlert)
    }

    // MARK: Hero

    private var hero: some View {
        DetailCard {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
            layout {
                BandChip(magnitude: quake.magnitude, size: .large)
                VStack(alignment: .leading, spacing: 6) {
                    SeverityLadder(band: quake.band)
                    Text(DetailFacts.bandLine(quake.band))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    if let magType = quake.magType?.nonEmpty {
                        Text("Magnitude type \(magType)")
                            .font(Typo.caption)
                            .foregroundStyle(Palette.ink2)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            Text(quake.displayPlace)
                .font(Typo.title)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if let line = facts.placeLine {
                VStack(alignment: .leading, spacing: 2) {
                    Text(line)
                        .font(.body)
                        .foregroundStyle(Palette.ink)
                    if let hint = facts.placeHint {
                        Text("USGS lists it as “\(hint)”")
                            .font(Typo.caption)
                            .foregroundStyle(Palette.ink2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }

            if let distanceText {
                Label(distanceText, systemImage: "location")
                    .font(Typo.dataSmall)
                    .foregroundStyle(Palette.ink2)
            }
        }
    }

    // MARK: Notes

    private func mergedNote(_ id: String) -> some View {
        DetailCard {
            Label("USGS merged report \(id) into this event.", systemImage: "arrow.triangle.merge")
                .font(.subheadline)
                .foregroundStyle(Palette.ink)
        }
    }

    private var tsunamiNote: some View {
        DetailCard {
            Label {
                VStack(alignment: .leading, spacing: 8) {
                    Text("USGS flagged this quake for tsunami review. This is not a tsunami warning. For official alerts see tsunami.gov.")
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Link("Open tsunami.gov", destination: DetailFacts.tsunamiURL)
                        .foregroundStyle(Palette.signal)
                        .frame(minHeight: 44)
                }
            } icon: {
                Image(systemName: "info.circle")
                    .foregroundStyle(Palette.ink2)
            }
            .font(.subheadline)
        }
    }

    // MARK: Clocks

    private var clocks: some View {
        DetailCard(title: "When it happened") {
            ForEach(facts.clocks()) { clock in
                VStack(alignment: .leading, spacing: 2) {
                    Text(clock.label)
                        .font(.subheadline)
                        .foregroundStyle(Palette.ink2)
                    Text("\(Text(clock.time).foregroundStyle(Palette.ink))  \(Text(clock.offsetText).font(Typo.dataSmall).foregroundStyle(Palette.ink2))")
                        .font(Typo.data)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(clock.accessibilityText))
            }
            if quake.isApproximateTimeZone {
                Text("≈ The epicenter's zone is estimated from its longitude.")
                    .font(Typo.caption)
                    .foregroundStyle(Palette.ink2)
            }
            if let updated = facts.updatedText() {
                Text(updated)
                    .font(Typo.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink2)
            }
        }
    }

    // MARK: Felt and intensity

    private var feltCard: some View {
        DetailCard(title: "Did people feel it?") {
            if let felt = quake.felt {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DetailFacts.feltText(felt))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.ink)
                    Text("sent to USGS by people who felt it")
                        .font(Typo.caption)
                        .foregroundStyle(Palette.ink2)
                }
                .accessibilityElement(children: .combine)
                if let cdi = quake.cdi {
                    IntensityRow(intensity: cdi, caption: String(localized: "What people reported feeling"))
                }
            } else {
                Text("No felt reports yet")
                    .font(.body)
                    .foregroundStyle(Palette.ink)
            }
            if let url = quake.feltReportURL {
                Link(destination: url) {
                    Label("Felt it? Tell USGS", systemImage: "hand.raised")
                }
                .actionRow()
            }
        }
    }

    private func measuredIntensityCard(_ mmi: Double) -> some View {
        DetailCard(title: "Measured intensity") {
            IntensityRow(intensity: mmi, caption: String(localized: "The strongest shaking USGS estimates from instruments"))
        }
    }

    // MARK: Facts

    private var factsCard: some View {
        DetailCard(title: "Details") {
            let items = facts.facts(unit: SharedSettings.units)
            if let alert = facts.pagerAlert {
                PagerAlertFact(alert: alert)
                Divider().overlay(Palette.hairline)
            }
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(items) { factCell($0) }
                }
            } else {
                Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 12) {
                    ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { index in
                        GridRow {
                            factCell(items[index])
                            if index + 1 < items.count { factCell(items[index + 1]) }
                        }
                    }
                }
            }

            if !duplicates.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(duplicates) { duplicate in
                        Text(DetailFacts.duplicateLine(duplicate))
                            .font(Typo.caption)
                            .foregroundStyle(Palette.ink2)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            Divider().overlay(Palette.hairline)

            AdaptiveLine(label: String(localized: "Coordinates")) {
                Text(facts.coordinatesText)
                    .font(Typo.dataSmall)
                    .foregroundStyle(Palette.ink)
                    .textSelection(.enabled)
            }
            Button(action: copyCoordinates) {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .tint(Palette.signal)
            .accessibilityLabel(copied ? Text("Coordinates copied") : Text("Copy coordinates"))
        }
    }

    private func factCell(_ fact: DetailFacts.Fact) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(fact.label)
                .font(Typo.caption)
                .foregroundStyle(Palette.ink2)
            Text(fact.value)
                .font(Typo.data)
                .foregroundStyle(Palette.ink)
                .textSelection(.enabled)
            if let note = fact.note {
                Text(note)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.ink2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    private var actionsCard: some View {
        DetailCard {
            VStack(spacing: 0) {
                Group {
                    if let url = quake.eventPageURL {
                        ShareLink(item: url, subject: Text(facts.shareText), message: Text(facts.shareText)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        ShareLink(item: facts.shareText) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .actionRow()
                if let url = quake.eventPageURL {
                    Divider().overlay(Palette.hairline)
                    Link(destination: url) {
                        Label("Open USGS event page", systemImage: "safari")
                    }
                    .actionRow()
                }
                if let url = quake.feltReportURL {
                    Divider().overlay(Palette.hairline)
                    Link(destination: url) {
                        Label("Did You Feel It? form", systemImage: "hand.raised")
                    }
                    .actionRow()
                }
                Divider().overlay(Palette.hairline)
                Button(action: copyCoordinates) {
                    Label(copied ? "Coordinates copied" : "Copy coordinates",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .actionRow()
            }
        }
    }

    private func copyCoordinates() {
        UIPasteboard.general.string = facts.coordinatesText
        copied = true
        AccessibilityNotification.Announcement(String(localized: "Coordinates copied")).post()
    }
}

#if DEBUG
#Preview("Felt, tsunami flag, merged") {
    NavigationStack {
        QuakeDetailView(quake: SampleQuakes.felt, mergedFromID: "us6000ue4x",
                        duplicates: [SampleQuakes.quake("ci41581512")])
    }
}

#Preview("PAGER yellow, dark") {
    NavigationStack { QuakeDetailView(quake: SampleQuakes.quake("us7000u61t")) }
        .preferredColorScheme(.dark)
}

#Preview("Offshore") {
    NavigationStack { QuakeDetailView(quake: SampleQuakes.offshore) }
}

#Preview("Small, dark") {
    NavigationStack { QuakeDetailView(quake: SampleQuakes.small) }
        .preferredColorScheme(.dark)
}
#endif
