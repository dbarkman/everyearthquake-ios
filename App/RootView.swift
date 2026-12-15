import SwiftUI

/// The tab bar: Recent, Map, Alerts and Search. On iPad the tabs become a sidebar (`.sidebarAdaptable`).
/// A quake opened from an alert or the widget appears as a sheet over the current tab.
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("Recent", systemImage: "list.bullet.rectangle", value: AppTab.recent) {
                RecentView()
            }
            Tab("Map", systemImage: "map", value: AppTab.map) {
                MapTabView()
            }
            Tab("Alerts", systemImage: "bell.badge", value: AppTab.alerts) {
                AlertsView()
            }
            Tab(value: AppTab.search, role: .search) {
                SearchView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(Palette.signal)
        .sheet(item: $app.externalQuake) { external in
            NavigationStack {
                QuakeLoaderView(eventID: external.eventID, openedFromAlert: external.fromAlert)
            }
        }
        .sheet(isPresented: $app.showingAbout) {
            NavigationStack { AboutView() }
        }
    }
}
