import SwiftUI

/// Chooses the fixed place alerts are measured from: a place search, one location fix on request, or coordinates
/// the person types. The location permission prompt can appear only from the Current Location button.
struct PlacePickerSheet: View {
    let onPick: (AlertPlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var query = ""
    @State private var results: [AlertPlace] = []
    @State private var searching = false
    @State private var locating = false
    @State private var locationProblem: LocationProblem?
    /// The location lookup in flight. Cancel, typing a search, choosing a result, entering coordinates or closing
    /// the sheet cancels it, so a fix that arrives late never replaces the person's choice.
    @State private var locateTask: Task<Void, Never>?

    private struct AnimationKey: Equatable {
        var results: [AlertPlace]
        var searching: Bool
        var locating: Bool
        var locationProblem: LocationProblem?
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                locationSection
                coordinatesSection
                resultsSection
            }
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .navigationTitle("Alert Place")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "City, address or landmark")
            .task(id: query) { await search() }
            .onChange(of: query) {
                if !trimmedQuery.isEmpty { locateTask?.cancel() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        locateTask?.cancel()
                        dismiss()
                    }
                }
            }
            .onDisappear { locateTask?.cancel() }
            .animation(reduceMotion ? nil : .default, value: AnimationKey(
                results: results, searching: searching, locating: locating, locationProblem: locationProblem
            ))
        }
    }

    private var locationSection: some View {
        Section {
            CurrentLocationRow(
                locating: locating, problem: locationProblem,
                hint: String(localized: "Reads your location once and sets it as the alert place")
            ) {
                locateTask?.cancel()
                locateTask = Task { await useCurrentLocation() }
            } title: {
                Label(CurrentLocation.title, systemImage: "location")
                    .foregroundStyle(Palette.signal)
            }
        } footer: {
            Text("This reads your location once, only when you tap it. Every Earthquake never tracks you in the background.")
                .foregroundStyle(Palette.ink2)
        }
        .listRowBackground(Palette.card)
    }

    private var coordinatesSection: some View {
        Section {
            NavigationLink {
                CoordinateEntryForm { place in choose(place) }
                    // Entering coordinates is a choice too: a location fix still on its way must not replace it.
                    .onAppear { locateTask?.cancel() }
            } label: {
                Label("Enter Coordinates", systemImage: "scope")
                    .foregroundStyle(Palette.signal)
            }
            .accessibilityHint(Text("Sets the alert place from a latitude and longitude"))
        }
        .listRowBackground(Palette.card)
    }

    @ViewBuilder private var resultsSection: some View {
        if !results.isEmpty {
            Section {
                ForEach(Array(results.enumerated()), id: \.offset) { _, place in
                    Button {
                        choose(place)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name)
                                .font(.body)
                                .foregroundStyle(Palette.ink)
                            Text(QuakeFormat.coordinates(latitude: place.latitude, longitude: place.longitude))
                                .font(Typo.dataSmall)
                                .foregroundStyle(Palette.ink2)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(place.name))
                        .accessibilityHint(Text("Sets this as the alert place"))
                    }
                }
            } header: {
                Text("Places").foregroundStyle(Palette.ink2)
            }
            .listRowBackground(Palette.card)
        } else if searching {
            Section {
                HStack {
                    ProgressView().tint(Palette.ink2)
                    Text("Searching…").foregroundStyle(Palette.ink2)
                }
                .accessibilityElement(children: .combine)
            }
            .listRowBackground(Palette.card)
        } else if !trimmedQuery.isEmpty {
            Section {
                Text("No places match “\(trimmedQuery)”.")
                    .foregroundStyle(Palette.ink2)
            }
            .listRowBackground(Palette.card)
        }
    }

    /// Waits for typing to pause, then searches. A new keystroke cancels this task through `.task(id:)`.
    private func search() async {
        let text = trimmedQuery
        guard !text.isEmpty else {
            results = []
            searching = false
            return
        }
        searching = true
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = await Places.search(text)
        guard !Task.isCancelled else { return }
        results = found
        searching = false
    }

    private func useCurrentLocation() async {
        locating = true
        locationProblem = nil
        defer { locating = false }
        switch await CurrentLocation.find() {
        case .found(let place): choose(place)
        case .failed(let problem): locationProblem = problem
        case nil: break
        }
    }

    private func choose(_ place: AlertPlace) {
        locateTask?.cancel()
        onPick(place)
        dismiss()
    }
}

#Preview {
    PlacePickerSheet { _ in }
}
