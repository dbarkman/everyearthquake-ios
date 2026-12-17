import StoreKit
import SwiftUI

/// When Every Earthquake asks for an App Store rating: as the person leaves a quake's Detail, once they have
/// opened the app on five different days, at most once per app version. Never during alert setup or on the
/// first open of a quake from an alert. iOS still decides whether the sheet appears.
struct ReviewPrompt {
    static let openDaysBeforeAsking = 5
    static let writeReviewURL = URL(string: "https://apps.apple.com/app/id1518750802?action=write-review")!

    private enum Key {
        static let openDays = "reviewOpenDays"
        static let lastOpenDay = "reviewLastOpenDay"
        static let askedVersion = "reviewAskedVersion"
    }

    let defaults: UserDefaults
    let appVersion: String
    let calendar: Calendar

    init(defaults: UserDefaults = .standard,
         appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
         calendar: Calendar = .current) {
        self.defaults = defaults
        self.appVersion = appVersion
        self.calendar = calendar
    }

    /// Counts the day the app came to the foreground (once per calendar day).
    func appOpened(at date: Date) {
        let day = dayKey(date)
        guard defaults.string(forKey: Key.lastOpenDay) != day else { return }
        defaults.set(day, forKey: Key.lastOpenDay)
        defaults.set(defaults.integer(forKey: Key.openDays) + 1, forKey: Key.openDays)
    }

    /// True when leaving this Detail should show the rating request now.
    /// `openedFromAlert` is true for a Detail reached by tapping an alert.
    func shouldAskOnDetailExit(openedFromAlert: Bool) -> Bool {
        !openedFromAlert
            && defaults.integer(forKey: Key.openDays) >= Self.openDaysBeforeAsking
            && defaults.string(forKey: Key.askedVersion) != appVersion
    }

    /// Called once the request was made, so this version never asks again.
    func markAsked() {
        defaults.set(appVersion, forKey: Key.askedVersion)
    }

    private func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// Attach to a quake's Detail. Asks for a rating as the person leaves it, when `ReviewPrompt` allows.
struct ReviewOnDetailExit: ViewModifier {
    let openedFromAlert: Bool
    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content.onDisappear {
            let prompt = ReviewPrompt()
            guard prompt.shouldAskOnDetailExit(openedFromAlert: openedFromAlert) else { return }
            prompt.markAsked()
            Task { @MainActor in
                // Let the pop animation finish before the sheet appears.
                try? await Task.sleep(for: .seconds(0.8))
                requestReview()
            }
        }
    }
}

extension View {
    func reviewPromptOnExit(openedFromAlert: Bool) -> some View {
        modifier(ReviewOnDetailExit(openedFromAlert: openedFromAlert))
    }
}
