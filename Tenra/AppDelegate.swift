//
//  AppDelegate.swift
//  Tenra
//
//  Created on 2026-02-14
//  Purpose: Handle notification delegation and automatic rescheduling
//

import UIKit
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        #if DEBUG
        // Screenshot capture mode: must run before PremiumManager.configure()
        // (founder flag) and before CurrencyRateStore is first touched (FX cache).
        ScreenshotDemoMode.applyEarlyOverridesIfNeeded()
        #endif

        CoreDataStack.shared.preWarm()

        // PostHog first: RevenueCat gets its install id when it is configured below.
        ProductAnalytics.shared.configure()

        // Configure RevenueCat as early as possible. Runs the one-time grandfathering
        // check while OnboardingState still reflects the pre-launch value (existing
        // user = already onboarded → Founding User). No-ops cleanly until the API key
        // is set in PremiumConfig, so launch is unaffected before monetization is live.
        PremiumManager.shared.configure()

        // MetricKit: keep the crash / hang / disk-write diagnostics iOS delivers, for
        // Settings › Help › Diagnostics. One cheap call; the payloads arrive later, off the main thread.
        DiagnosticsCenter.shared.startCollectingPayloads()

        // Set notification delegate
        UNUserNotificationCenter.current().delegate = self

        // A tap off a text field hides the keyboard, on every screen and sheet.
        KeyboardDismissal.shared.start()

        // Background insights refresh — registration must happen before launch
        // completes. Scheduling happens on scenePhase → .background (TenraApp).
        BackgroundInsightsRefresher.shared.register()

        // Note: applicationDidBecomeActive fires naturally after launch completes —
        // no need to post it manually here (it fired before TransactionStore existed).

        return true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {

        // Clear any badge left over from delivered subscription notifications.
        UNUserNotificationCenter.current().setBadgeCount(0)

        // Also drop already-delivered notifications from the lock screen / NC so
        // their badge counts don't re-add when iOS re-applies the badge.
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()

        // Post notification to reschedule all subscriptions
        NotificationCenter.default.post(name: .applicationDidBecomeActive, object: nil)
    }

    func applicationWillResignActive(_ application: UIApplication) {
        // Flush debounced aggregate persists before the app may be suspended/killed.
        NotificationCenter.default.post(name: .applicationWillResignActive, object: nil)
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Called when a notification is delivered while the app is in the foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {

        // Ten's evening reminder asks the person to open Tenra and record the day: while Tenra
        // is open at its time it has nothing to ask, so it stays out of sight.
        if notification.request.identifier.hasPrefix(SpendingReminder.identifierPrefix) {
            completionHandler([])
            return
        }
        // Show notification even when app is in foreground
        completionHandler([.banner, .sound, .badge])
    }

    /// Called when user taps on a notification
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let identifier = response.notification.request.identifier
        // What opened the app (`open_via`), counted at the tap; an open without one is the icon.
        UsageEvents.shared.count(.openVia(.notification(identifier: identifier)))

        // The reminder for someone who recorded nothing yet → Home, with the category grid
        // lit again if there is still nothing (ContentView's hint).
        if identifier == FirstEntryNudge.identifier {
            FirstEntryNudge.noteTapped()
        }

        // Insight signal tap → switch to the Analytics tab (audit 2026-07).
        if identifier.hasPrefix(InsightSignalService.notificationIdPrefix) {
            NotificationCenter.default.post(name: .insightSignalNotificationTapped, object: nil)
        }

        // "Check a payment" (WalletReviewNotifier) → the To review list. The flag is read by
        // MainTabView on a warm launch and on its first appearance after a cold one.
        if identifier.hasPrefix(WalletReviewNotifier.identifierPrefix) {
            WalletCaptureStore.shared.isReviewRequested = true
        }

        // Ten's evening reminder → the way to record an expense. Cold launch: the coordinator
        // takes the stash in init(); warm: MainTabView takes the notification.
        if identifier.hasPrefix(SpendingReminder.identifierPrefix) {
            AppCoordinator.pendingQuickAddOnLaunch = AppCoordinator.QuickAdd(category: nil)
            NotificationCenter.default.post(name: .spendingReminderTapped, object: nil)
        }

        // Parse notification ID: "subscription_{seriesId}_{offsetDays}"
        if identifier.hasPrefix("subscription_") {
            let components = identifier.components(separatedBy: "_")
            if components.count >= 3 {
                let seriesId = components[1]

                // Cold-launch path: coordinator may not exist yet — stash for init().
                // Warm-launch path: post a Notification so MainTabView.onReceive
                // can switch tabs and set the live coordinator's pending id.
                AppCoordinator.pendingDeepLinkSeriesIdOnLaunch = seriesId
                NotificationCenter.default.post(
                    name: .subscriptionNotificationTapped,
                    object: nil,
                    userInfo: ["seriesId": seriesId]
                )
            }
        }

        completionHandler()
    }
}
