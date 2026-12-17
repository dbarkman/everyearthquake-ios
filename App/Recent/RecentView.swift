import SwiftUI

/// The Recent tab: window chips, the band summary, the strongest quake, and every quake in the window with
/// duplicate reports merged. A split view on iPad; a stack on iPhone.
struct RecentView: View {
    @State private var model: RecentModel
    @State private var selection: MergedQuake?
    @State private var compactColumn = NavigationSplitViewColumn.sidebar
    @State private var showingFilters = false

    @Environment(AppModel.self) private var app
    @Environment(AlertsStore.self) private var alerts
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: RecentModel = RecentModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            feed
                .navigationTitle("Recent")
                .toolbar { toolbar }
                .sheet(isPresented: $showingFilters) {
                    NavigationStack {
                        RecentFilterSheet(filters: model.filters) { model.apply($0) }
                    }
                }
        } detail: {
            if let selection {
                QuakeDetailView(quake: selection.primary, duplicates: selection.duplicates)
                    .id(selection.id)
            } else {
                ContentUnavailableView(
                    "Choose a quake",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Its details appear here.")
                )
                .foregroundStyle(Palette.ink, Palette.ink2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.paper)
            }
        }
        .task(id: model.key) { await model.activate() }
        .task(id: alerts.prefs.place) { await model.loadLatestNear(place: alerts.prefs.place) }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await model.refreshIfStale()
                await model.loadLatestNear(place: alerts.prefs.place)
            }
        }
    }

    // MARK: - Feed

    private var feed: some View {
        List(selection: $selection) {
            header
            content
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .refreshable { await model.reload(clearing: false) }
        .animation(reduceMotion ? nil : .default, value: model.revision)
        .animation(.default, value: model.phase)
        .safeAreaInset(edge: .bottom) {
            if let latest = model.latestNear {
                LatestNearBar(latest: latest) { open(model.entry(for: latest.quake)) }
            }
        }
        .animation(.default, value: model.latestNear)
    }

    @ViewBuilder private var header: some View {
        Section {
            WindowChips(selection: $model.window)
                .plainRow()
            if let summary = model.filters.summary {
                Button {
                    showingFilters = true
                } label: {
                    Label(summary, systemImage: "line.3.horizontal.decrease")
                        .font(Typo.caption.weight(.semibold))
                        .foregroundStyle(Palette.signal)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Filters: \(summary)"))
                .accessibilityHint(Text("Opens the filters"))
                .plainRow()
            }
            if !model.bandCounts.isEmpty || model.band != nil {
                BandSummaryRow(counts: model.bandCounts, window: model.window, selected: model.band) { band in
                    model.select(band)
                }
                .plainRow()
            }
            if let strongest = model.strongest {
                StrongestCard(entry: strongest, window: model.window) { open(strongest) }
                    .plainRow()
            }
        }
    }

    @ViewBuilder private var content: some View {
        if model.entries.isEmpty {
            switch model.phase {
            case .loading:
                placeholderRows
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't load quakes", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Retry") { Task { await model.reload(clearing: false) } }
                        .buttonStyle(.bordered)
                        .foregroundStyle(Palette.signal)
                }
                .foregroundStyle(Palette.ink, Palette.ink2)
                .plainRow()
            case .loaded:
                ContentUnavailableView(
                    "No quakes",
                    systemImage: "checkmark.circle",
                    description: Text(emptyMessage)
                )
                .foregroundStyle(Palette.ink, Palette.ink2)
                .plainRow()
            }
        } else {
            if case .failed(let message) = model.phase {
                RefreshNotice(message: message) { Task { await model.reload(clearing: false) } }
                    .plainRow()
            }
            if model.groupsByDay {
                ForEach(model.sections) { section in
                    Section {
                        rows(section.entries, showsDate: false)
                    } header: {
                        Text(QuakeFormat.dayHeader(section.day))
                            .font(Typo.header)
                            .foregroundStyle(Palette.ink)
                            .textCase(nil)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            } else {
                Section {
                    rows(model.entries, showsDate: true)
                }
            }
            Section { pagingFooter }
        }
    }

    private func rows(_ entries: [MergedQuake], showsDate: Bool) -> some View {
        ForEach(entries) { entry in
            QuakeRow(entry: entry, showsDate: showsDate)
                .tag(entry)
                .listRowBackground(selection == entry ? Palette.signal.opacity(0.14) : Palette.paper)
                .listRowSeparatorTint(Palette.hairline)
        }
    }

    @ViewBuilder private var pagingFooter: some View {
        switch model.paging {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text("Loading more quakes"))
                .plainRow()
                .task(id: model.pageKey) { await model.loadMore() }
        case .failed(let message):
            RefreshNotice(message: message) { Task { await model.loadMore() } }
                .plainRow()
        case .exhausted:
            EmptyView()
        }
    }

    /// Redacted rows while the first page loads, read by VoiceOver as one "Loading quakes" element.
    private var placeholderRows: some View {
        VStack(spacing: 12) {
            ForEach(PlaceholderFeed.entries) { entry in
                QuakeRow(entry: entry)
                Divider().overlay(Palette.hairline)
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Loading quakes"))
        .plainRow()
    }

    private var emptyMessage: String {
        if let band = model.band {
            return String(localized: "No \(band.word) quakes \(model.window.phrase).")
        }
        return model.filters.isDefault
            ? String(localized: "USGS hasn't recorded any quakes \(model.window.phrase).")
            : String(localized: "No quakes match these filters \(model.window.phrase).")
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .largeTitle) {
            Text("Recent")
                .font(Typo.title)
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Filters", systemImage: model.filters.isDefault
                ? "line.3.horizontal.decrease.circle"
                : "line.3.horizontal.decrease.circle.fill") {
                showingFilters = true
            }
            .accessibilityValue(Text(model.filters.summary ?? String(localized: "None")))
            Button("About", systemImage: "info.circle") { app.showingAbout = true }
        }
    }

    private func open(_ entry: MergedQuake) {
        selection = entry
        compactColumn = .detail
    }
}

/// A short inline message with a Retry button, shown over a feed that is still on screen.
private struct RefreshNotice: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(message)
                .font(Typo.caption)
                .foregroundStyle(Palette.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry", action: retry)
                .font(Typo.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(Palette.signal)
        }
    }
}

/// Stand-in rows for the loading state. Always redacted, so their text never shows.
private enum PlaceholderFeed {
    static let entries: [MergedQuake] = (0..<8).map { index in
        MergedQuake(
            primary: Quake(id: "placeholder-\(index)", magnitude: 2.5, time: 0, depth: 10,
                           latitude: 0, longitude: 0, place: "00 km NNW of a quake place"),
            duplicates: []
        )
    }
}

private extension View {
    /// A list row on the paper background with no separator or selection.
    func plainRow() -> some View {
        listRowBackground(Palette.paper)
            .listRowSeparator(.hidden)
    }
}

#if DEBUG
#Preview {
    RecentView(model: RecentModel(
        fetch: { query in query.start == 0 ? SampleQuakes.all : [] },
        count: { _ in RecentFeed.bandCounts(DuplicateMerger.merge(SampleQuakes.all)) }
    ))
        .environment(AppModel.shared)
        .environment(AlertsStore.shared)
}
#endif
