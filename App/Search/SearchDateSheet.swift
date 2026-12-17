import SwiftUI

/// Chooses the first and last day of a custom search, starting from the chosen days or the span of the active preset.
/// Cancel (or swiping the sheet away) keeps the current window; Apply searches the chosen days.
struct SearchDateSheet: View {
    let apply: (SearchDateRange) -> Void

    @State private var from: Date
    @State private var to: Date
    @Environment(\.dismiss) private var dismiss

    /// The person's calendar days in their zone, in the app's Gregorian calendar, as quake dates are shown.
    private static var calendar: Calendar {
        var calendar = QuakeFormat.gregorian
        calendar.timeZone = .current
        return calendar
    }

    private static var earliest: Date {
        SearchDateRange.earliest.date(calendar: calendar)
    }

    init(window: SearchWindow, apply: @escaping (SearchDateRange) -> Void) {
        self.apply = apply
        let calendar = Self.calendar
        let range = window.dateSheetRange(calendar: calendar)
        _from = State(initialValue: range.from.date(calendar: calendar))
        _to = State(initialValue: range.to.date(calendar: calendar))
    }

    var body: some View {
        Form {
            Section {
                DatePicker("From", selection: $from, in: Self.earliest...max(to, Self.earliest), displayedComponents: .date)
                DatePicker("To", selection: $to, in: min(from, .now)...Date.now, displayedComponents: .date)
            } footer: {
                Text("USGS records reach back to 1567, but few events are recorded before 1900. Each day starts and ends in your time zone.")
                    .foregroundStyle(Palette.ink2)
            }
            .listRowBackground(Palette.card)
        }
        .foregroundStyle(Palette.ink)
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .tint(Palette.signal)
        .navigationTitle("Custom Dates")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") {
                    apply(SearchDateRange(from: from, to: to, calendar: Self.calendar))
                    dismiss()
                }
            }
        }
    }
}

#if DEBUG
#Preview("Custom dates") {
    NavigationStack {
        SearchDateSheet(window: .month) { _ in }
    }
}
#endif
