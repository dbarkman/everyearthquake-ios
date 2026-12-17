import SwiftUI
import UIKit

/// The Alerts tab: what sends an alert, a health checklist, the on switch, magnitude, an optional fixed place
/// and radius, and a test alert. Every save goes through `AlertsStore`.
struct AlertsView: View {
    @Environment(AlertsStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var editor = AlertsEditor()
    @State private var enabling = false
    @State private var permissionRefused = false
    @State private var choosingPlace = false
    @State private var adoptedOnce = false

    @ScaledMetric(relativeTo: .body) private var minTarget: CGFloat = 44

    private var draft: AlertPrefs { editor.draft }

    private struct AnimationKey: Equatable {
        var draft: AlertPrefs
        var enabled: Bool
        var enabling: Bool
        var permissionRefused: Bool
        var health: AlertsStore.Health
        var checking: Bool
        var testState: AlertsStore.TestState
        var lastError: String?
        var summary: String
    }

    private var animationKey: AnimationKey {
        AnimationKey(
            draft: draft, enabled: store.prefs.enabled, enabling: enabling, permissionRefused: permissionRefused,
            health: store.health, checking: store.checkingServer, testState: store.testState,
            lastError: store.lastError, summary: store.summarySentence
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                heroSection
                switchSection
                magnitudeSection
                placeSection
                testSection
            }
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .foregroundStyle(Palette.ink)
            .navigationTitle("Alerts")
            .refreshable { await store.refresh() }
            .animation(reduceMotion ? nil : .default, value: animationKey)
            .sheet(isPresented: $choosingPlace) {
                PlacePickerSheet { place in
                    edit {
                        $0.place = place
                        $0.placeFromServerPending = false
                    }
                }
            }
            .onChange(of: store.prefs, initial: true) { _, prefs in
                // The first adopt replaces the editor's placeholder defaults; it is not a change to animate.
                var transaction = Transaction()
                transaction.disablesAnimations = !adoptedOnce
                withTransaction(transaction) { editor.adopt(prefs) }
                adoptedOnce = true
            }
            .onDisappear {
                Task { await editor.flush(to: store) }
            }
        }
    }

    // MARK: - Hero

    private var heroSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("What sends an alert")
                    .font(Typo.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Palette.ink2)
                Text(store.summarySentence)
                    .font(Typo.header)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)

            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(healthLines(now: context.date)) { line in
                        StatusLineView(line: line)
                        if line.action == .openNotificationSettings {
                            openSettingsButton(UIApplication.openNotificationSettingsURLString)
                        }
                    }
                    if let error = store.lastError {
                        StatusLineView(line: AlertsLogic.errorLine(error))
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .listRowBackground(Palette.card)
    }

    private func healthLines(now: Date) -> [AlertsLogic.StatusLine] {
        AlertsLogic.healthLines(
            health: store.health,
            authorization: store.authorization,
            checking: store.checkingServer,
            enabled: store.prefs.enabled,
            now: now
        )
    }

    private func openSettingsButton(_ urlString: String) -> some View {
        Button("Open Settings") {
            if let url = URL(string: urlString) { openURL(url) }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Palette.signal)
        .frame(minHeight: minTarget)
    }

    // MARK: - On switch

    private var switchSection: some View {
        Section {
            Toggle("Earthquake alerts", isOn: Binding(
                get: { store.prefs.enabled || enabling },
                set: { setEnabled($0) }
            ))
            .disabled(enabling)
            if permissionRefused && !store.notificationsAllowed {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Every Earthquake can't send alerts until notifications are allowed for it in Settings.")
                        .font(Typo.caption)
                        .foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    openSettingsButton(UIApplication.openNotificationSettingsURLString)
                }
            }
        }
        .listRowBackground(Palette.card)
    }

    /// The only place the notification permission prompt can appear.
    private func setEnabled(_ on: Bool) {
        enabling = on
        Task {
            let accepted = await store.setEnabled(on)
            enabling = false
            permissionRefused = !accepted
        }
    }

    // MARK: - Magnitude

    private var magnitudeSection: some View {
        Section {
            Picker(selection: binding(\.minMagnitude)) {
                ForEach(AlertPrefs.magnitudeChoices, id: \.self) { magnitude in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AlertsLogic.magnitudeLabel(magnitude))
                            .foregroundStyle(Palette.ink)
                        Text(AlertPrefs.rateText(for: magnitude))
                            .font(Typo.caption)
                            .foregroundStyle(Palette.ink2)
                    }
                    .tag(magnitude)
                }
            } label: {
                Text("Magnitude")
            }
            .pickerStyle(.navigationLink)
            SeverityStrip(threshold: draft.minMagnitude) { band in
                edit { $0.minMagnitude = AlertsLogic.threshold(tapping: band) }
            }
        } footer: {
            Text("Worldwide: \(AlertPrefs.rateText(for: draft.minMagnitude)).")
                .foregroundStyle(Palette.ink2)
        }
        .listRowBackground(Palette.card)
    }

    // MARK: - Place

    private var placeSection: some View {
        Section {
            Toggle("Only near a place", isOn: binding(\.limitToPlace))
            if draft.limitToPlace {
                Button {
                    choosingPlace = true
                } label: {
                    placeRow
                }
                Picker("Radius", selection: binding(\.radius)) {
                    ForEach(AlertsLogic.radiusChoices(including: draft.radius), id: \.self) { radius in
                        Text(AlertsLogic.radiusLabel(radius, units: draft.units)).tag(radius)
                    }
                }
                .pickerStyle(.menu)
                Picker("Units", selection: Binding(
                    get: { draft.units },
                    set: { new in
                        edit {
                            $0.radius = AlertsLogic.convertRadius($0.radius, from: $0.units, to: new)
                            $0.units = new
                        }
                    }
                )) {
                    ForEach(DistanceUnit.allCases) { unit in
                        Text(AlertsLogic.unitTitle(unit)).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Units")
            }
        } footer: {
            if draft.limitToPlace && draft.place == nil && !draft.placeFromServerPending {
                Text("Choose a place, or alerts stay worldwide.")
                    .foregroundStyle(Palette.ink2)
            }
        }
        .listRowBackground(Palette.card)
    }

    private var placeRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Place")
                    .font(Typo.caption)
                    .foregroundStyle(Palette.ink2)
                if let place = draft.place {
                    Text(place.name).foregroundStyle(Palette.ink)
                    // The radius is measured from this point, which a typed or located place's name can sit
                    // some way from.
                    Text(place.coordinatesText)
                        .font(Typo.dataSmall)
                        .foregroundStyle(Palette.ink2)
                } else if draft.placeFromServerPending {
                    HStack(spacing: 8) {
                        // Spin only while the server is being asked; a record with no saved coordinates
                        // leaves the place pending, and a spinner then would never stop.
                        if store.checkingServer {
                            ProgressView().tint(Palette.ink2)
                        }
                        Text("Using the place saved by an earlier version")
                            .foregroundStyle(Palette.ink)
                    }
                } else {
                    Text("Choose a place").foregroundStyle(Palette.signal)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.ink2)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(placeAccessibilityLabel))
        .accessibilityHint(Text("Opens place search"))
        .accessibilityAddTraits(.isButton)
    }

    private var placeAccessibilityLabel: String {
        if let place = draft.place { return String(localized: "Alert place, \(place.name), \(place.coordinatesText)") }
        if draft.placeFromServerPending { return String(localized: "Alert place, using the place saved by an earlier version") }
        return String(localized: "Choose a place")
    }

    // MARK: - Test

    private var testSection: some View {
        Section {
            Button {
                Task { await store.sendTest() }
            } label: {
                Label("Send Test Alert", systemImage: "paperplane")
                    .foregroundStyle(canSendTest ? Palette.signal : Palette.ink2)
            }
            .disabled(!canSendTest)
            if let line = AlertsLogic.testLine(state: store.testState, enabled: store.prefs.enabled, allowed: store.notificationsAllowed) {
                StatusLineView(line: line)
            }
        } footer: {
            Text("Every Earthquake reports quakes after USGS publishes them, usually within minutes. It is not an early warning system.")
                .foregroundStyle(Palette.ink2)
        }
        .listRowBackground(Palette.card)
    }

    private var canSendTest: Bool {
        AlertsLogic.canSendTest(state: store.testState, enabled: store.prefs.enabled, allowed: store.notificationsAllowed)
    }

    // MARK: - Saving

    private func edit(_ change: @escaping (inout AlertPrefs) -> Void) {
        editor.edit(change, saveTo: store)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AlertPrefs, Value>) -> Binding<Value> {
        Binding(
            get: { editor.draft[keyPath: keyPath] },
            set: { value in edit { $0[keyPath: keyPath] = value } }
        )
    }
}

#Preview {
    AlertsView()
        .environment(AlertsStore(defaults: UserDefaults(suiteName: "AlertsPreview") ?? .standard))
        .tint(Palette.signal)
}
