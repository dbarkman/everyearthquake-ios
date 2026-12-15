import SwiftUI
import UIKit

/// About, shown in a sheet from Recent: version, rating and feedback, how alerts work, the magnitude bands,
/// data credits and links.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    /// False when the device has no mail app; the address then shows with a copy button.
    @State private var canSendMail = true
    @State private var copied = false

    private let app = AppVersion()

    private var feedbackURL: URL {
        FeedbackMail.url(app: app, systemVersion: UIDevice.current.systemVersion)
    }

    var body: some View {
        List {
            header
            actions
            alertsSection
            bandsSection
            creditsSection
            linksSection
            footer
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .animation(.default, value: [canSendMail, copied])
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .onAppear { canSendMail = UIApplication.shared.canOpenURL(feedbackURL) }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("Every Earthquake")
                .font(Typo.title)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(app.text)
                .font(Typo.dataSmall)
                .foregroundStyle(Palette.ink2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .listRowBackground(Palette.paper)
    }

    private var actions: some View {
        Section {
            Button { openURL(ReviewPrompt.writeReviewURL) } label: {
                AboutRowLabel(title: String(localized: "Rate Every Earthquake"), systemImage: "star")
            }
            .listRowBackground(Palette.card)
            if canSendMail {
                Button {
                    openURL(feedbackURL) { accepted in
                        if !accepted { canSendMail = false }
                    }
                } label: {
                    AboutRowLabel(title: String(localized: "Send Feedback"), systemImage: "envelope")
                }
                .listRowBackground(Palette.card)
            } else {
                mailFallback
            }
        }
    }

    /// The support address with a copy button, for a device with no mail app.
    private var mailFallback: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                mailAddress
                Spacer()
                copyButton
            }
            VStack(alignment: .leading, spacing: 8) {
                mailAddress
                copyButton
            }
        }
        .listRowBackground(Palette.card)
    }

    private var mailAddress: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Send feedback to")
                .font(Typo.caption)
                .foregroundStyle(Palette.ink2)
            Text(verbatim: FeedbackMail.address)
                .font(.body)
                .foregroundStyle(Palette.ink)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private var copyButton: some View {
        Button {
            UIPasteboard.general.string = FeedbackMail.address
            copied = true
        } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.signal)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(copied ? "Address copied" : "Copy the support address"))
    }

    private var alertsSection: some View {
        Section("How alerts work") {
            Text("Every Earthquake's server sends an alert when USGS publishes a quake that matches your magnitude and place. USGS publishes a quake minutes or more after it happens, so an alert is not an early warning.")
                .font(.body)
                .foregroundStyle(Palette.ink)
                .listRowBackground(Palette.card)
        }
    }

    /// Swatch beside its range, stacked at accessibility text sizes so neither clips.
    private var bandLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private var bandsSection: some View {
        Section {
            ForEach(Band.allCases) { band in
                bandLayout {
                    BandSwatch(band: band)
                    Text(band.rangeText)
                        .font(Typo.data)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(band.word), magnitude \(band.rangeText)"))
                .listRowBackground(Palette.card)
            }
        } header: {
            Text("Magnitude bands")
        } footer: {
            Text("Every quake shows its magnitude with one decimal and its band word.")
                .foregroundStyle(Palette.ink2)
        }
    }

    private var creditsSection: some View {
        Section {
            CreditRow(title: String(localized: "Earthquake data"), source: "U.S. Geological Survey")
            CreditRow(title: String(localized: "Place names and time zones"), source: "BigDataCloud")
            CreditRow(title: String(localized: "Maps"), source: "Apple Maps")
        } header: {
            Text("Data")
        } footer: {
            Text("Every Earthquake shows quakes after USGS publishes them.")
                .foregroundStyle(Palette.ink2)
        }
    }

    private var linksSection: some View {
        Section {
            Link(destination: AboutLinks.support) {
                AboutRowLabel(title: String(localized: "Support"), systemImage: "questionmark.circle", external: true)
            }
            .listRowBackground(Palette.card)
            Link(destination: AboutLinks.privacy) {
                AboutRowLabel(title: String(localized: "Privacy Policy"), systemImage: "hand.raised", external: true)
            }
            .listRowBackground(Palette.card)
        }
    }

    private var footer: some View {
        Text("Made by Red Mesa Studios")
            .font(Typo.caption)
            .foregroundStyle(Palette.ink2)
            .frame(maxWidth: .infinity)
            .listRowBackground(Palette.paper)
    }
}

/// An action row: signal icon, ink title, and an arrow for links that leave the app.
private struct AboutRowLabel: View {
    let title: String
    let systemImage: String
    var external = false

    var body: some View {
        HStack {
            Label {
                Text(title).foregroundStyle(Palette.ink)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(Palette.signal)
            }
            Spacer()
            if external {
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.ink2)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }
}

/// A credit: what the data is, then who provides it. Restacks when both don't fit on one line.
private struct CreditRow: View {
    let title: String
    let source: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                titleText
                Spacer()
                sourceText
            }
            VStack(alignment: .leading, spacing: 2) {
                titleText
                sourceText
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title): \(source)"))
        .listRowBackground(Palette.card)
    }

    private var titleText: some View {
        Text(title).foregroundStyle(Palette.ink)
    }

    private var sourceText: some View {
        Text(verbatim: source).foregroundStyle(Palette.ink2)
    }
}

/// The band word on the band's fill, like the feed chip without a numeral.
private struct BandSwatch: View {
    let band: Band

    @ScaledMetric(relativeTo: .caption) private var minWidth: CGFloat = 84

    var body: some View {
        Text(band.word)
            .font(.caption.weight(.semibold))
            .textCase(.uppercase)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(band.text)
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .frame(minWidth: minWidth)
            .background(band.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                if band.needsOutline {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Palette.outline, lineWidth: 1)
                }
            }
    }
}

#Preview {
    NavigationStack { AboutView() }
}
