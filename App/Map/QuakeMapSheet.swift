import SwiftUI

/// The selection sheet: chip, place, the three clocks (epicenter, yours, UTC), depth, and a Details button that
/// pushes the full Detail inside the sheet's own navigation stack.
struct QuakeMapSheet: View {
    let entry: MergedQuake
    @Binding var detent: PresentationDetent
    let onClose: () -> Void

    @State private var path: [MergedQuake] = []
    @Environment(\.dynamicTypeSize) private var typeSize

    private var quake: Quake { entry.primary }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                summary
                    .padding()
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Palette.paper)
            .navigationTitle(QuakeFormat.magnitudeLabel(quake.magnitude))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", action: onClose)
                }
            }
            .navigationDestination(for: MergedQuake.self) { entry in
                QuakeDetailView(quake: entry.primary, duplicates: entry.duplicates)
            }
        }
        .onChange(of: path.isEmpty) { _, isEmpty in
            detent = isEmpty ? .medium : .large
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            clocks
            facts
            NavigationLink(value: entry) {
                Text("Details")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Palette.signal)
        }
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            BandChip(magnitude: quake.magnitude)
            VStack(alignment: .leading, spacing: 3) {
                Text(quake.displayPlace)
                    .font(Typo.header)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let line = quake.bdcLine, line != quake.displayPlace {
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(QuakeFormat.ago(quake.date))
                    .font(Typo.dataSmall)
                    .foregroundStyle(Palette.ink2)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var clocks: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(MapText.clocks(for: quake)) { clock in
                VStack(alignment: .leading, spacing: 2) {
                    Text(clock.title)
                        .font(Typo.caption)
                        .foregroundStyle(Palette.ink2)
                    Text(clock.time)
                        .font(Typo.data)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding()
        .background(Palette.card, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        }
    }

    @ViewBuilder private var facts: some View {
        let lines = factLines
        if !lines.isEmpty {
            Text(lines.joined(separator: " · "))
                .font(Typo.dataSmall)
                .foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var factLines: [String] {
        var lines: [String] = []
        if let depth = QuakeFormat.depth(quake.depth, unit: SharedSettings.units) { lines.append(depth) }
        if entry.reportCount > 1 { lines.append(String(localized: "\(entry.reportCount) reports")) }
        if quake.type != "earthquake" { lines.append(quake.type.capitalized) }
        return lines
    }
}

#if DEBUG
#Preview {
    @Previewable @State var detent = PresentationDetent.medium
    Color.clear.sheet(isPresented: .constant(true)) {
        QuakeMapSheet(entry: MergedQuake(primary: SampleQuakes.felt, duplicates: []), detent: $detent, onClose: {})
            .presentationDetents([.medium, .large], selection: $detent)
    }
}
#endif
