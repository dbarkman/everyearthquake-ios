import SwiftUI

/// Edits a copy of the saved filters. Cancel (or swiping the sheet away) discards the copy; Apply saves it.
struct RecentFilterSheet: View {
    let apply: (RecentFilters) -> Void

    @State private var draft: RecentFilters
    @Environment(\.dismiss) private var dismiss

    init(filters: RecentFilters, apply: @escaping (RecentFilters) -> Void) {
        self.apply = apply
        _draft = State(initialValue: filters)
    }

    var body: some View {
        Form {
            Section {
                Picker("Minimum magnitude", selection: $draft.minMagnitude) {
                    ForEach(RecentFilters.magnitudeChoices, id: \.self) { magnitude in
                        Text(RecentFilters.magnitudeChoiceLabel(magnitude)).tag(magnitude)
                    }
                }
            } footer: {
                Text("USGS records about 350 quakes a day worldwide, most of them Micro.")
                    .foregroundStyle(Palette.ink2)
            }
            .listRowBackground(Palette.card)

            Section {
                Picker("Order", selection: $draft.sort) {
                    ForEach(QuakeSort.allCases) { sort in
                        Text(sort.label).tag(sort)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Order")
                    .foregroundStyle(Palette.ink2)
            } footer: {
                Text(FilterNotes.intensityOrders)
                    .foregroundStyle(Palette.ink2)
            }
            .listRowBackground(Palette.card)

            Section {
                Toggle("Include other events", isOn: $draft.includeOtherEvents)
            } footer: {
                Text(FilterNotes.otherEvents)
                    .foregroundStyle(Palette.ink2)
            }
            .listRowBackground(Palette.card)

            Section {
                Button("Restore Defaults") { draft = RecentFilters() }
                    .foregroundStyle(draft.isDefault ? Palette.ink2 : Palette.signal)
                    .disabled(draft.isDefault)
            }
            .listRowBackground(Palette.card)
        }
        .foregroundStyle(Palette.ink)
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .tint(Palette.signal)
        .animation(.default, value: draft)
        .navigationTitle("Filters")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") {
                    apply(draft)
                    dismiss()
                }
            }
        }
    }
}
