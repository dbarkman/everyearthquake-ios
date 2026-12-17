import SwiftUI

/// The Search tab: find a place, then see the quakes USGS recorded near it, newest first.
struct SearchView: View {
    @State private var model = SearchModel()

    var body: some View {
        NavigationStack {
            SearchContent(model: model)
                .navigationTitle("Search")
                .searchable(text: $model.text, placement: Self.placement, prompt: "Search a place")
        }
    }

    /// iOS 26 turns the bottom bar into the search field. iOS 27 keeps the Search tab inside the bar and shows
    /// no field for it, so there the field sits at the top of the page, always visible.
    private static var placement: SearchFieldPlacement {
        if #available(iOS 27, *) { .navigationBarDrawer(displayMode: .always) } else { .automatic }
    }
}

/// Reads `isSearching`, so it sits inside the view `.searchable` is applied to.
private struct SearchContent: View {
    @Bindable var model: SearchModel

    @Environment(\.isSearching) private var isSearching
    @Environment(\.dismissSearch) private var dismissSearch
    @Environment(AlertsStore.self) private var alerts

    private enum Mode: Equatable { case suggestions, matches, results }

    /// Everything whose change redraws the list, so one animation covers every state change.
    private struct DisplayKey: Equatable {
        let mode: Mode
        let phase: SearchModel.Phase
        let matching: Bool
        let matchCount: Int
        let entryCount: Int
        let hasMore: Bool
        let moreFailed: Bool
        let recentCount: Int
    }

    private var mode: Mode {
        if !model.text.isEmpty { return .matches }
        if isSearching || model.place == nil { return .suggestions }
        return .results
    }

    private var displayKey: DisplayKey {
        DisplayKey(
            mode: mode, phase: model.phase, matching: model.matching, matchCount: model.matches.count,
            entryCount: model.entries.count, hasMore: model.results.hasMore, moreFailed: model.moreError != nil,
            recentCount: model.recents.count
        )
    }

    var body: some View {
        List {
            switch mode {
            case .suggestions: suggestions
            case .matches: matches
            case .results: results
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .animation(.default, value: displayKey)
        .task(id: model.text) { await model.findPlaces() }
        .task(id: model.request) {
            if let request = model.request { await model.load(request) }
        }
        .navigationDestination(for: MergedQuake.self) { entry in
            QuakeDetailView(quake: entry.primary, duplicates: entry.duplicates)
        }
    }

    private func choose(_ place: AlertPlace) {
        model.choose(place)
        dismissSearch()
    }

    // MARK: - Suggestions

    @ViewBuilder private var suggestions: some View {
        let alertPlace = alerts.prefs.place
        if let alertPlace {
            Section {
                Button { choose(alertPlace) } label: {
                    PlaceLabel(title: String(localized: "Near my alert place"), subtitle: alertPlace.name, systemImage: "bell")
                }
                .accessibilityLabel(Text("Near my alert place, \(alertPlace.name)"))
                .listRowBackground(Palette.card)
            }
        }
        if !model.recents.isEmpty {
            Section {
                ForEach(model.recents, id: \.name) { place in
                    Button { choose(place) } label: {
                        PlaceLabel(title: place.name, subtitle: nil, systemImage: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel(Text("Recent search, \(place.name)"))
                    .listRowBackground(Palette.card)
                }
            } header: {
                HStack {
                    Text("Recent searches")
                    Spacer()
                    Button("Clear") { model.clearRecents() }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.signal)
                        .accessibilityLabel(Text("Clear recent searches"))
                }
                .foregroundStyle(Palette.ink2)
            }
        }
        if alertPlace == nil && model.recents.isEmpty {
            ContentUnavailableView(
                "Search a place",
                systemImage: "magnifyingglass",
                description: Text("Find a city, region or address to see the quakes USGS recorded near it.")
            )
            .listRowBackground(Palette.paper)
        }
    }

    // MARK: - Place matches

    @ViewBuilder private var matches: some View {
        if model.matches.isEmpty {
            if model.matching {
                ProgressView("Finding places")
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Palette.paper)
            } else {
                ContentUnavailableView.search(text: model.text)
                    .listRowBackground(Palette.paper)
            }
        } else {
            Section {
                ForEach(Array(model.matches.enumerated()), id: \.offset) { _, place in
                    Button { choose(place) } label: {
                        PlaceLabel(
                            title: place.name,
                            subtitle: QuakeFormat.coordinates(latitude: place.latitude, longitude: place.longitude),
                            systemImage: "mappin.and.ellipse"
                        )
                    }
                    .listRowBackground(Palette.card)
                }
            }
        }
    }

    // MARK: - Results

    @ViewBuilder private var results: some View {
        if let request = model.request {
            Section {
                ResultsHeader(request: request, phase: model.phase, count: model.entries.count, hasMore: model.results.hasMore)
                    .listRowBackground(Palette.paper)
                    .listRowSeparator(.hidden)
                SearchFilters(model: model, units: request.units)
                    .listRowBackground(Palette.paper)
                    .listRowSeparator(.hidden)
            }
            switch model.phase {
            case .idle, .loading:
                ProgressView("Loading quakes")
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Palette.paper)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't load quakes", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await model.load(request) } }
                }
                .listRowBackground(Palette.paper)
            case .loaded where model.entries.isEmpty:
                ContentUnavailableView("No quakes found", systemImage: "magnifyingglass", description: Text(request.emptyText()))
                    .listRowBackground(Palette.paper)
            case .loaded:
                Section {
                    ForEach(model.entries) { entry in
                        NavigationLink(value: entry) {
                            QuakeRow(entry: entry, units: request.units, showsDate: true)
                        }
                        .listRowBackground(Palette.card)
                    }
                    if model.results.hasMore {
                        moreRow
                    }
                }
            }
        }
    }

    @ViewBuilder private var moreRow: some View {
        if let message = model.moreError {
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.ink2)
                Button("Try Again") { model.moreError = nil }
                    .foregroundStyle(Palette.signal)
            }
            .listRowBackground(Palette.card)
        } else {
            ProgressView("Loading more")
                .frame(maxWidth: .infinity)
                .listRowBackground(Palette.card)
                .task(id: model.results.nextStart) { await model.loadMore() }
        }
    }
}

/// A place row: icon, name and an optional second line.
private struct PlaceLabel: View {
    let title: String
    let subtitle: String?
    let systemImage: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(Typo.dataSmall)
                        .foregroundStyle(Palette.ink2)
                }
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Palette.signal)
        }
    }
}

/// The place name in serif and how many quakes the search found.
private struct ResultsHeader: View {
    let request: SearchRequest
    let phase: SearchModel.Phase
    let count: Int
    let hasMore: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(request.place.name)
                .font(Typo.title)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(line)
                .font(Typo.dataSmall)
                .foregroundStyle(Palette.ink2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var line: String {
        if phase == .loaded { return request.summary(count: count, hasMore: hasMore) }
        let scope = request.scope()
        return String(localized: "Quakes \(scope)")
    }
}

/// Radius chips, window chips and the minimum-magnitude menu.
private struct SearchFilters: View {
    @Bindable var model: SearchModel
    let units: DistanceUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(SearchRequest.radiusChoices, id: \.self) { radius in
                        FilterChip(
                            title: SearchRequest.radiusText(radius, units: units),
                            isSelected: model.radius == radius
                        ) { model.radius = radius }
                        .accessibilityLabel(Text("Within \(SearchRequest.radiusText(radius, units: units))"))
                    }
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(SearchWindow.allCases) { window in
                        FilterChip(title: window.title, isSelected: model.window == window) { model.window = window }
                            .accessibilityLabel(Text("Last \(window.title)"))
                    }
                    Menu {
                        Picker("Minimum magnitude", selection: $model.minMagnitude) {
                            ForEach(SearchRequest.magnitudeChoices, id: \.self) { value in
                                Text(SearchRequest.magnitudeTitle(value)).tag(value)
                            }
                        }
                    } label: {
                        ChipLabel(title: SearchRequest.magnitudeTitle(model.minMagnitude), isSelected: model.minMagnitude > 0, showsMenu: true)
                    }
                    .accessibilityLabel(Text("Minimum magnitude"))
                    .accessibilityValue(Text(SearchRequest.magnitudeTitle(model.minMagnitude)))
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

private struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ChipLabel(title: title, isSelected: isSelected, showsMenu: false)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A capsule chip. Selection shows as a heavier signal border and bold text, not color alone.
private struct ChipLabel: View {
    let title: String
    let isSelected: Bool
    let showsMenu: Bool

    @ScaledMetric(relativeTo: .subheadline) private var minTarget: CGFloat = 44

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .monospacedDigit()
            if showsMenu {
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .font(.subheadline.weight(isSelected ? .semibold : .regular))
        .foregroundStyle(isSelected ? Palette.signal : Palette.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Palette.card, in: Capsule())
        .overlay {
            Capsule().strokeBorder(isSelected ? Palette.signal : Palette.hairline, lineWidth: isSelected ? 2 : 1)
        }
        .frame(minHeight: minTarget)
        .contentShape(Rectangle())
    }
}

#Preview {
    SearchView()
        .environment(AlertsStore.shared)
}
