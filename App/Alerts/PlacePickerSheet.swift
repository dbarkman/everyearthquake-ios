import CoreLocation
import SwiftUI
import UIKit

/// Chooses the fixed place alerts are measured from: a place search, or one location fix on request.
/// The location permission prompt can appear only from the "Use My Current Location" button.
struct PlacePickerSheet: View {
    let onPick: (AlertPlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var query = ""
    @State private var results: [AlertPlace] = []
    @State private var searching = false
    @State private var locating = false
    @State private var locationProblem: LocationProblem?
    /// The location lookup in flight. Cancel, choosing a search result or closing the sheet cancels it, so a
    /// fix that arrives late never replaces the person's choice.
    @State private var locateTask: Task<Void, Never>?

    private enum LocationProblem: Equatable {
        case denied, unavailable
    }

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
                resultsSection
            }
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .navigationTitle("Alert Place")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "City, address or landmark")
            .task(id: query) { await search() }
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
            Button {
                locateTask?.cancel()
                locateTask = Task { await useCurrentLocation() }
            } label: {
                HStack {
                    Label("Use My Current Location", systemImage: "location")
                        .foregroundStyle(Palette.signal)
                    Spacer()
                    if locating {
                        ProgressView()
                            .tint(Palette.ink2)
                            .accessibilityLabel("Finding your location")
                    }
                }
            }
            .disabled(locating)
            if let locationProblem {
                Text(locationProblem == .denied
                     ? "Location is off for Every Earthquake. Allow it in Settings, or search for a place."
                     : "Your location isn't available right now. Search for a place instead.")
                    .font(Typo.caption)
                    .foregroundStyle(Palette.ink2)
                if locationProblem == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(url) }
                        .foregroundStyle(Palette.signal)
                }
            }
        } footer: {
            Text("Every Earthquake reads your location once, only when you tap this. It never tracks you in the background.")
                .foregroundStyle(Palette.ink2)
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
        let fix = await OneShotLocation.shared.requestLocation()
        guard !Task.isCancelled else { return }
        guard let location = fix else {
            let status = OneShotLocation.shared.authorization
            locationProblem = status == .denied || status == .restricted ? .denied : .unavailable
            return
        }
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        let name = await Places.name(latitude: lat, longitude: lon) ?? QuakeFormat.coordinates(latitude: lat, longitude: lon)
        guard !Task.isCancelled else { return }
        choose(AlertPlace(name: name, latitude: lat, longitude: lon))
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
