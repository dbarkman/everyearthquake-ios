import SwiftUI

/// The Search tab: choose where to look (a place, the current location, the alert place, coordinates or worldwide),
/// then see the events USGS recorded there, filtered by time, magnitude and type, in the chosen order.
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AlertsStore.self) private var alerts

    @State private var enteringCoordinates = false
    @State private var choosingDates = false

    private enum Mode: Equatable { case suggestions, matches, results }

    /// Everything whose change redraws the list, so one animation covers every state change.
    private struct DisplayKey: Equatable {
        let mode: Mode
        let request: SearchRequest?
        let phase: SearchModel.Phase
        let matching: Bool
        let matchCount: Int
        let entryCount: Int
        let hasMore: Bool
        let reachedLimit: Bool
        let moreFailed: Bool
        let recentCount: Int
        let locating: Bool
        let locationProblem: LocationProblem?
    }

    private var mode: Mode {
        if !model.text.isEmpty { return .matches }
        if isSearching || model.origin == nil { return .suggestions }
        return .results
    }

    private var displayKey: DisplayKey {
        DisplayKey(
            mode: mode, request: model.request, phase: model.phase, matching: model.matching,
            matchCount: model.matches.count, entryCount: model.entries.count, hasMore: model.results.hasMore,
            reachedLimit: model.results.reachedLimit, moreFailed: model.moreError != nil,
            recentCount: model.recents.count, locating: model.locating, locationProblem: model.locationProblem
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
        .animation(reduceMotion ? nil : .default, value: displayKey)
        .task(id: model.text) { await model.findPlaces() }
        .task(id: model.request) {
            if let request = model.request { await model.load(request) }
        }
        // However the origin was chosen (a row, a location fix, coordinates), the search field closes.
        .onChange(of: model.choiceCount) { dismissSearch() }
        .navigationDestination(for: MergedQuake.self) { entry in
            QuakeDetailView(quake: entry.primary, duplicates: entry.duplicates)
        }
        .sheet(isPresented: $enteringCoordinates) {
            NavigationStack {
                CoordinateEntryForm(confirmTitle: "Search Here") { place in
                    model.choose(place)
                    enteringCoordinates = false
                }
                // Entering coordinates is a choice too: a location fix still on its way must not replace it.
                .onAppear { model.cancelLocate() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { enteringCoordinates = false }
                    }
                }
            }
        }
        .sheet(isPresented: $choosingDates) {
            NavigationStack {
                SearchDateSheet(window: model.window) { model.window = .custom($0) }
            }
        }
    }

    // MARK: - Suggestions

    @ViewBuilder private var suggestions: some View {
        Section {
            currentLocationRow
            if let alertPlace = alerts.prefs.place {
                // Often a location fix from Alerts, which, like Current Location, stays out of recent searches.
                Button { model.choose(alertPlace, remember: false) } label: {
                    PlaceLabel(title: String(localized: "Near my alert place"), subtitle: alertPlace.name, systemImage: "bell")
                }
                .accessibilityLabel(Text("Near my alert place, \(alertPlace.name)"))
                .listRowBackground(Palette.card)
            }
            Button {
                model.cancelLocate()
                enteringCoordinates = true
            } label: {
                PlaceLabel(title: String(localized: "Enter Coordinates"), subtitle: nil, systemImage: "scope")
            }
            .accessibilityHint(Text("Searches around a latitude and longitude you type"))
            .listRowBackground(Palette.card)
            Button { model.chooseAnywhere() } label: {
                PlaceLabel(
                    title: String(localized: "Worldwide"),
                    subtitle: String(localized: "Every place, with no radius"),
                    systemImage: "globe"
                )
            }
            .listRowBackground(Palette.card)
        } header: {
            Text("Search from")
                .foregroundStyle(Palette.ink2)
        } footer: {
            Text("You can also search for a city, address or landmark. Search reads your location only when you tap Current Location, and Every Earthquake never tracks you in the background.")
                .foregroundStyle(Palette.ink2)
        }

        if !model.recents.isEmpty {
            Section {
                ForEach(model.recents, id: \.self) { place in
                    Button { model.choose(place) } label: {
                        PlaceLabel(title: place.name, subtitle: place.coordinatesText, systemImage: "clock.arrow.circlepath")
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
    }

    /// Current Location, a spinner while the fix is on its way, and what to do when it can't be read.
    private var currentLocationRow: some View {
        CurrentLocationRow(
            locating: model.locating, problem: model.locationProblem,
            hint: String(localized: "Reads your location once and searches around it")
        ) {
            model.useCurrentLocation()
        } title: {
            PlaceLabel(title: CurrentLocation.title, subtitle: nil, systemImage: "location")
        }
        .listRowBackground(Palette.card)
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
                    Button { model.choose(place) } label: {
                        PlaceLabel(
                            title: place.name,
                            subtitle: place.coordinatesText,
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
                ResultsHeader(request: request, phase: model.phase, count: model.entries.count,
                              hasMore: model.results.hasMore || model.results.reachedLimit)
                    .listRowBackground(Palette.paper)
                    .listRowSeparator(.hidden)
                SearchFilters(model: model, units: request.units) { choosingDates = true }
                    .listRowBackground(Palette.paper)
                    .listRowSeparator(.hidden)
            }
            switch model.phase {
            case .idle, .loading:
                ProgressView(String(localized: "Loading \(request.eventType.plural)"))
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Palette.paper)
            case .failed(let message):
                ContentUnavailableView {
                    Label(String(localized: "Couldn't load \(request.eventType.plural)"), systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await model.load(request) } }
                }
                .listRowBackground(Palette.paper)
            case .loaded where model.entries.isEmpty:
                ContentUnavailableView("Nothing found", systemImage: "magnifyingglass", description: Text(request.emptyText()))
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
                } footer: {
                    if model.results.reachedLimit {
                        Text("The list stops here, at the most results one search can page through. Narrow the dates or raise the magnitude to see the rest.")
                            .foregroundStyle(Palette.ink2)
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

/// The origin's name in serif, its coordinates, and what the search found.
private struct ResultsHeader: View {
    let request: SearchRequest
    let phase: SearchModel.Phase
    let count: Int
    let hasMore: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(request.origin.title)
                .font(Typo.title)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            // The point the radius is measured from: a typed point or a location fix can carry the name of a
            // place some way off.
            if let place = request.origin.place {
                Text(place.coordinatesText)
                    .font(Typo.dataSmall)
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(phase == .loaded ? request.summary(count: count, hasMore: hasMore) : request.heading())
                .font(Typo.dataSmall)
                .foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Radius chips (around a place only), time chips with Custom, and the magnitude, event type and order menus.
private struct SearchFilters: View {
    @Bindable var model: SearchModel
    let units: DistanceUnit
    let chooseDates: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.origin?.isAnywhere == false {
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
                .transition(.opacity)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(SearchWindow.presets, id: \.self) { window in
                            FilterChip(title: window.title(), isSelected: model.window == window) { model.window = window }
                                .accessibilityLabel(Text(window.accessibilityName()))
                        }
                        customChip
                            .id(Self.customChipID)
                    }
                }
                // Chosen days sit on the last chip, so it scrolls into view whenever it holds them.
                .onAppear { revealCustomChip(proxy, animated: false) }
                .onChange(of: model.window) { revealCustomChip(proxy, animated: true) }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    magnitudeMenu
                    eventTypeMenu
                    sortMenu
                }
            }
            if let note = model.request?.filterNote {
                Text(note)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .transition(.opacity)
            }
        }
        .scrollIndicators(.hidden)
    }

    private static let customChipID = "customDates"

    private func revealCustomChip(_ proxy: ScrollViewProxy, animated: Bool) {
        guard model.window.customRange != nil else { return }
        withAnimation(animated && !reduceMotion ? .default : nil) {
            proxy.scrollTo(Self.customChipID, anchor: .trailing)
        }
    }

    /// "Custom", or the chosen days once there are some. Opens the date sheet either way.
    private var customChip: some View {
        let custom = model.window.customRange != nil
        return FilterChip(title: custom ? model.window.title() : String(localized: "Custom"), isSelected: custom) {
            chooseDates()
        }
        .accessibilityLabel(Text("Custom dates"))
        .accessibilityValue(custom ? Text(model.window.accessibilityName()) : Text(""))
        .accessibilityHint(Text("Choose the first and last day to search"))
    }

    private var magnitudeMenu: some View {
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

    private var eventTypeMenu: some View {
        Menu {
            Picker("Events", selection: $model.eventType) {
                ForEach(SearchEventType.allCases) { type in
                    Text(type.title).tag(type)
                }
            }
        } label: {
            ChipLabel(title: model.eventType.title, isSelected: model.eventType != .earthquakes, showsMenu: true)
        }
        .accessibilityLabel(Text("Events"))
        .accessibilityValue(Text(model.eventType.title))
        .accessibilityHint(Text(FilterNotes.otherEvents))
    }

    private var sortMenu: some View {
        Menu {
            Picker("Order", selection: $model.sort) {
                ForEach(QuakeSort.allCases) { sort in
                    Text(sort.label).tag(sort)
                }
            }
        } label: {
            ChipLabel(title: model.sort.label, isSelected: model.sort != .time, showsMenu: true)
        }
        .accessibilityLabel(Text("Order"))
        .accessibilityValue(Text(model.sort.label))
        .accessibilityHint(Text(FilterNotes.intensityOrders))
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
