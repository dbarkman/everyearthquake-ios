import SwiftUI
import UserNotifications

@main
struct EveryEarthquakeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(AppModel.shared)
                .environment(AlertsStore.shared)
                .onOpenURL { url in
                    if let link = DeepLink(url: url) { AppModel.shared.open(link) }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            ReviewPrompt().appOpened(at: .now)
            Task { await AlertsStore.shared.refresh() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await AlertsStore.shared.didRegister(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    /// Alerts show as banners while the app is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// Tapping an alert opens its quake (or the Alerts tab for a test alert).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let eventID = info["eventId"] as? String
        let isTest = (info["test"] as? Int) == 1 || (info["test"] as? Bool) == true
        await MainActor.run {
            AppModel.shared.openNotification(eventID: eventID, isTest: isTest)
        }
    }
}
