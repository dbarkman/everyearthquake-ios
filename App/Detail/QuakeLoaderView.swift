import SwiftUI

/// Loads one quake by id (an alert tap or the widget) and shows its Detail. Handles a merged id (the surviving
/// event comes back with a different id), a retraction, and an unknown id.
struct QuakeLoaderView: View {
    let eventID: String
    var openedFromAlert = false

    enum Phase: Equatable {
        case loading
        case loaded(Quake, mergedFrom: String?)
        case retracted
        case notFound
        case failed(String)
    }

    @State private var phase: Phase = .loading
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        content
            .animation(.default, value: phase)
            .task(id: eventID) { await load() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Loading quake")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.paper)
        case .loaded(let quake, let mergedFrom):
            QuakeDetailView(quake: quake, mergedFromID: mergedFrom, openedFromAlert: openedFromAlert)
        case .retracted:
            ContentUnavailableView(
                "Retracted by USGS",
                systemImage: "xmark.circle",
                description: Text("USGS withdrew this report. It was likely a false detection or a duplicate.")
            )
            .background(Palette.paper)
        case .notFound:
            ContentUnavailableView(
                "Quake not found",
                systemImage: "questionmark.circle",
                description: Text("This quake isn't in the record yet. Try again in a minute.")
            )
            .background(Palette.paper)
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't load the quake", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await load() } }
            }
            .background(Palette.paper)
        }
    }

    private func load() async {
        phase = .loading
        do {
            switch try await APIClient.shared.earthquake(id: eventID) {
            case .found(let quake):
                phase = .loaded(quake, mergedFrom: quake.id == eventID ? nil : eventID)
            case .retracted:
                phase = .retracted
            case .notFound:
                phase = .notFound
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
