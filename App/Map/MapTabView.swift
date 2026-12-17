import MapKit
import SwiftUI

/// The Map tab: a muted, full-bleed map of one window of quakes (Day, or Week at M2.5+), each a band glyph sized
/// by magnitude. Tapping one opens a sheet with its three clocks and a way into Detail. Never asks for location;
/// shows the person's position only when they already allowed it elsewhere in the app.
struct MapTabView: View {
    @State private var model = MapModel()
    @State private var position: MapCameraPosition = .region(MapGeometry.world)
    @State private var hasFitted = false
    @State private var selected: MergedQuake?
    /// Separate from `selected` so the sheet keeps its content while it slides away; `selected` clears on dismiss.
    @State private var isSheetPresented = false
    @State private var detent: PresentationDetent = .medium

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            map
                .navigationTitle("Map")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fit All", systemImage: "arrow.up.left.and.arrow.down.right") { fitAll() }
                            .disabled(model.entries.isEmpty)
                    }
                }
                .safeAreaInset(edge: .top) { topControls }
                .safeAreaInset(edge: .bottom, alignment: .leading) {
                    MapLegend(window: model.window, quakeCount: model.loadedWindow == model.window ? model.entries.count : nil)
                        .padding([.horizontal, .bottom])
                }
        }
        .task(id: model.window) { await model.refreshIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.refreshIfNeeded() }
        }
        .onChange(of: model.entries) { _, entries in
            guard !hasFitted, !entries.isEmpty else { return }
            hasFitted = true
            withAnimation(reduceMotion ? nil : .default) {
                position = .region(fittingRegion)
            }
        }
        .sheet(isPresented: $isSheetPresented, onDismiss: { if !isSheetPresented { selected = nil } }) {
            if let selected {
                QuakeMapSheet(entry: selected, detent: $detent) { isSheetPresented = false }
                    .id(selected.id)
                    .presentationDetents([.medium, .large], selection: $detent)
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                    .presentationBackground(Palette.paper)
            }
        }
    }

    private var map: some View {
        Map(position: $position) {
            if OneShotLocation.shared.isAuthorized {
                UserAnnotation()
            }
            ForEach(model.entries) { entry in
                Annotation(coordinate: coordinate(of: entry.primary), anchor: .center) {
                    QuakeMarker(quake: entry.primary, isSelected: entry.id == selected?.id) { select(entry) }
                } label: {
                    Text(entry.primary.displayPlace)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        // A tap on open map closes the sheet. A tap on a marker goes to its button instead and switches the sheet.
        .onTapGesture {
            if isSheetPresented { isSheetPresented = false }
        }
    }

    private var topControls: some View {
        VStack(spacing: 8) {
            MapWindowChips(selection: $model.window, isLoading: model.isLoading)
            if case .failed(let message) = model.phase {
                StatusCard(message: message) { Task { await model.load() } }
            } else if model.phase == .loaded, model.entries.isEmpty {
                StatusCard(message: String(localized: "No quakes in this window yet."), retry: nil)
            }
        }
        .padding(.horizontal)
        .animation(.default, value: model.phase)
    }

    private var fittingRegion: MKCoordinateRegion {
        MapGeometry.fittingRegion(for: model.entries.map { coordinate(of: $0.primary) })
    }

    private func coordinate(of quake: Quake) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: quake.latitude, longitude: quake.longitude)
    }

    private func select(_ entry: MergedQuake) {
        if !isSheetPresented { detent = .medium }
        selected = entry
        isSheetPresented = true
    }

    private func fitAll() {
        withAnimation(reduceMotion ? nil : .default) {
            position = .region(fittingRegion)
        }
    }
}

/// The floating Day / Week control, on glass, with a spinner while a window loads.
private struct MapWindowChips: View {
    @Binding var selection: MapWindow
    let isLoading: Bool

    @ScaledMetric private var minimumTarget: CGFloat = 44

    var body: some View {
        HStack(spacing: 4) {
            ForEach(MapWindow.allCases) { window in
                let isSelected = window == selection
                Button { selection = window } label: {
                    Text(window.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? Palette.card : Palette.ink)
                        .padding(.horizontal, 18)
                        .frame(minHeight: minimumTarget)
                        .background {
                            Capsule()
                                .fill(Palette.signal)
                                .opacity(isSelected ? 1 : 0)
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityHint(Text(window.legendNote))
            }
            if isLoading {
                ProgressView()
                    .padding(.horizontal, 8)
                    .accessibilityLabel(Text("Loading quakes"))
            }
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .animation(.default, value: selection)
        .animation(.default, value: isLoading)
    }
}

/// A short message under the window chips: a load error with Try Again, or an empty window.
private struct StatusCard: View {
    let message: String
    let retry: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let retry {
                Button("Try Again", action: retry)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.signal)
            }
        }
        .padding(12)
        .background(Palette.card, in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        }
    }
}

#Preview {
    MapTabView()
}
