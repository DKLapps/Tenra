//
//  FirstEntryNudge.swift
//  Tenra
//
//  One reminder the day after the install for someone who left without recording anything
//  (docs/domains/analytics.md §Funnels: in 1.11-1.12 none of 37 such people opened Tenra the
//  next day). Scheduled once in the install's life, when the app leaves the front with no
//  records yet, for the next day at the hour it was used (10:00 at the earliest, 20:00 at the
//  latest); removed as soon as anything is recorded. It uses the permission Tenra already has,
//  the quiet (provisional) one included, and never asks for one. A tap opens Home with
//  Ten's first-entry card (FirstEntryCard), or, once that is hidden, the category grid lit again
//  (ContentView's hint).
//

import Foundation
import UserNotifications

@MainActor
enum FirstEntryNudge {

    static let identifier = "firstEntryNudge"
    /// Set once the reminder was scheduled: it is never scheduled again.
    nonisolated static let scheduledKey = "firstEntryNudge.scheduled"

    /// The earliest and latest hour it comes at.
    nonisolated static let earliestHour = 10
    nonisolated static let latestHour = 20

    // The seam for the tests (FirstEntryNudgeTests); the app keeps the system's.
    static var center: SpendingReminderCenter = SystemSpendingReminderCenter()

    /// The next day at `now`'s hour and minute, moved into 10:00...20:00.
    nonisolated static func fireDate(after now: Date, calendar: Calendar = .current) -> Date? {
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: tomorrow)
        let hour = parts.hour ?? earliestHour
        if hour < earliestHour {
            parts.hour = earliestHour
            parts.minute = 0
        } else if hour >= latestHour {
            parts.hour = latestHour
            parts.minute = 0
        }
        return calendar.date(from: parts)
    }

    /// Whether to schedule it now: never twice, never for someone with records or before
    /// onboarding is over.
    nonisolated static func shouldSchedule(recordCount: Int, onboarded: Bool, alreadyScheduled: Bool) -> Bool {
        onboarded && recordCount == 0 && !alreadyScheduled
    }

    /// The app leaves the front (TenraApp). Nothing without a permission: tried again next time.
    static func scheduleIfNeeded(
        recordCount: Int, onboarded: Bool, now: Date = Date(), defaults: UserDefaults = .standard
    ) async {
        guard shouldSchedule(
            recordCount: recordCount, onboarded: onboarded, alreadyScheduled: defaults.bool(forKey: scheduledKey)
        ) else { return }
        let status = await center.authorizationStatus()
        guard status == .authorized || status == .provisional, let date = fireDate(after: now) else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "firstEntryNudge.title")
        content.body = String(localized: "firstEntryNudge.body")
        content.sound = .default
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        await center.add(UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        ))
        defaults.set(true, forKey: scheduledKey)
        UsageEvents.shared.count(.nudge, now: now)
    }

    /// Something was recorded: the reminder has nothing to ask.
    static func cancel() {
        center.remove([identifier])
    }

    /// The reminder was tapped: Home lights the category grid again while nothing is recorded
    /// and Ten's first-entry card is hidden.
    static func noteTapped(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: FeatureTourState.Hint.homeCategories.rawValue)
    }
}
