import SwiftUI

/// Latitude and longitude fields in decimal degrees, as rows for a List or Form section. A "lat, lon" pair pasted
/// into either field fills both. Each field says inline what is wrong with it, and has a sign button because the
/// decimal keypad has no minus key. Once both read, a row shows the point as the app writes coordinates. The List
/// holding these rows animates changes to `entry`, so a row appearing and the confirm button changing move together.
struct CoordinateFields: View {
    @Binding var entry: CoordinateEntry
    /// Puts the cursor in the latitude field when the fields appear.
    var focusesOnAppear = false

    @FocusState private var focus: CoordinateParser.Axis?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Modifiers on a Group reach every row, so the one-off ones sit on the first row only.
        Group {
            field(.latitude)
                .modifier(singletons)
            field(.longitude)
            if let coordinate = entry.coordinate {
                Label(coordinate.formatted, systemImage: "mappin.and.ellipse")
                    .font(Typo.dataSmall)
                    .foregroundStyle(Palette.ink2)
                    .accessibilityLabel(Text("Reads as \(coordinate.formatted)"))
            }
        }
    }

    /// Spreads a pasted or typed pair, adds the keyboard's sign and Done buttons, and focuses on appear.
    private var singletons: Singletons {
        Singletons(entry: $entry, focus: $focus, focusesOnAppear: focusesOnAppear)
    }

    private struct Singletons: ViewModifier {
        @Binding var entry: CoordinateEntry
        var focus: FocusState<CoordinateParser.Axis?>.Binding
        let focusesOnAppear: Bool

        func body(content: Content) -> some View {
            content
                // A paste arrives as one change of several characters; typing a pair key by key would split it at
                // the first digit of the longitude, so typed text spreads only when the field loses focus.
                .onChange(of: entry.latitudeText) { old, new in
                    if new.count - old.count > 1, entry.spreadPair(from: .latitude) { focus.wrappedValue = nil }
                }
                .onChange(of: entry.longitudeText) { old, new in
                    if new.count - old.count > 1, entry.spreadPair(from: .longitude) { focus.wrappedValue = nil }
                }
                .onChange(of: focus.wrappedValue) { old, _ in
                    if let old { entry.spreadPair(from: old) }
                }
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        if let axis = focus.wrappedValue {
                            CoordinateSignButton(axis: axis) { entry.toggleSign(axis) }
                        }
                        Spacer()
                        Button("Done") { focus.wrappedValue = nil }
                    }
                }
                .task {
                    if focusesOnAppear { focus.wrappedValue = .latitude }
                }
        }
    }

    private func field(_ axis: CoordinateParser.Axis) -> some View {
        let problem = entry.problem(for: axis)
        // At accessibility sizes the sign button moves under the field, so the value keeps the row's full width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 4) {
            Text(title(axis))
                .font(Typo.caption)
                .foregroundStyle(Palette.ink2)
                .accessibilityHidden(true)
            layout {
                TextField(title(axis), text: binding(axis), prompt: Text(prompt(axis)).foregroundStyle(Palette.ink2))
                    .font(Typo.data)
                    .foregroundStyle(Palette.ink)
                    .keyboardType(.decimalPad)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focus, equals: axis)
                    // The problem comes first, so VoiceOver says why the confirm button stays dimmed.
                    .accessibilityHint(Text(problem.map { "\($0) \(hint(axis))" } ?? hint(axis)))
                signButton(axis)
                    .buttonStyle(.bordered)
                    .tint(Palette.signal)
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(Typo.caption)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: problem) { old, new in
            // A new problem is announced as it appears, so a VoiceOver user hears it without leaving the field.
            if let new, new != old { AccessibilityNotification.Announcement(new).post() }
        }
    }

    private func signButton(_ axis: CoordinateParser.Axis) -> some View {
        CoordinateSignButton(axis: axis) { entry.toggleSign(axis) }
    }

    private func binding(_ axis: CoordinateParser.Axis) -> Binding<String> {
        Binding(get: { entry.text(for: axis) }, set: { entry.setText($0, for: axis) })
    }

    private func title(_ axis: CoordinateParser.Axis) -> String {
        axis == .latitude ? String(localized: "Latitude") : String(localized: "Longitude")
    }

    private func prompt(_ axis: CoordinateParser.Axis) -> String {
        axis == .latitude ? String(localized: "−90 to 90") : String(localized: "−180 to 180")
    }

    private func hint(_ axis: CoordinateParser.Axis) -> String {
        axis == .latitude
            ? String(localized: "Decimal degrees. South is negative.")
            : String(localized: "Decimal degrees. West is negative.")
    }
}

/// Flips a coordinate field's sign, since the decimal keypad has no minus key.
private struct CoordinateSignButton: View {
    let axis: CoordinateParser.Axis
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var minTarget: CGFloat = 44

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus.forwardslash.minus")
                .frame(minWidth: minTarget, minHeight: minTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(axis == .latitude ? "Switch latitude between north and south"
                                                   : "Switch longitude between east and west"))
    }
}

/// A screen for choosing a place by its coordinates, pushed inside a NavigationStack. Names the place by reverse
/// geocoding when MapKit has a name, else by its coordinates, then hands it to `onPick`.
struct CoordinateEntryForm: View {
    /// The confirm button's title.
    var confirmTitle: LocalizedStringKey = "Use These Coordinates"
    let onPick: (AlertPlace) -> Void

    @State private var entry: CoordinateEntry
    @State private var naming = false
    /// The reverse geocode in flight; leaving the screen cancels it so a late name never picks a place.
    @State private var namingTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Everything whose change redraws the form: the fields (rows appearing, the confirm button enabling) and the
    /// naming spinner.
    private struct AnimationKey: Equatable {
        let entry: CoordinateEntry
        let naming: Bool
    }

    init(initial: Coordinate? = nil, confirmTitle: LocalizedStringKey = "Use These Coordinates",
         onPick: @escaping (AlertPlace) -> Void) {
        self.confirmTitle = confirmTitle
        self.onPick = onPick
        _entry = State(initialValue: initial.map { CoordinateEntry($0) } ?? CoordinateEntry())
    }

    var body: some View {
        List {
            Section {
                CoordinateFields(entry: $entry, focusesOnAppear: true)
            } footer: {
                Text(footer)
                    .foregroundStyle(Palette.ink2)
            }
            .listRowBackground(Palette.card)

            Section {
                Button(action: confirm) {
                    HStack {
                        Text(confirmTitle)
                            .foregroundStyle(entry.coordinate == nil ? Palette.ink2 : Palette.signal)
                        Spacer()
                        if naming {
                            ProgressView()
                                .tint(Palette.ink2)
                                .accessibilityLabel("Finding a name for this place")
                        }
                    }
                }
                .disabled(entry.coordinate == nil || naming)
            }
            .listRowBackground(Palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .navigationTitle("Enter Coordinates")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { namingTask?.cancel() }
        .animation(reduceMotion ? nil : .default, value: AnimationKey(entry: entry, naming: naming))
    }

    /// "Use decimal degrees. … such as “33.45, -112.07”, into either field." with the locale's decimal mark.
    private var footer: String {
        let example = "\(33.45.formatted()), \((-112.07).formatted())"
        return String(localized: "Use decimal degrees: south latitudes and west longitudes are negative. You can paste both values together, such as “\(example)”, into either field.")
    }

    private func confirm() {
        guard let coordinate = entry.coordinate else { return }
        naming = true
        namingTask?.cancel()
        namingTask = Task {
            let place = await Places.place(latitude: coordinate.latitude, longitude: coordinate.longitude)
            guard !Task.isCancelled else { return }
            naming = false
            onPick(place)
        }
    }
}

#if DEBUG
#Preview("Coordinate entry") {
    NavigationStack {
        CoordinateEntryForm(initial: Coordinate(latitude: 33.4484, longitude: -112.074)) { _ in }
    }
}
#endif
