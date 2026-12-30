//
//  WeeklyDigestScheduler.swift
//  Tenra
//
//  Insights product audit 2026-07 — Phase D.
//  Schedules the "weekly summary" local notification for 09:00 on the first day of
//  the week (Settings › Dates and amounts, AppCalendar) — the single most-liked analytical
//  push across benchmark apps (Copilot: Monday, Apple Card: Sunday). Local-notifications-only constraint: content is computed from
//  the LAST insights recompute and re-scheduled on every recompute, so the body
//  names the week it covers (a stale digest reads as "week of 3–9 July", never
//  as silently wrong numbers).
//

import Foundation
import UserNotifications
import os

@MainActor
final class WeeklyDigestScheduler {
    static let shared = WeeklyDigestScheduler()

    private static let logger = Logger(subsystem: "Tenra", category: "WeeklyDigestScheduler")

    /// Reuses the insight-signal prefix so a tap deep-links to the Analytics tab.
    /// `nonisolated` so `InsightSignalService.staleSignalRequestIds` (a pure,
    /// nonisolated function) can exclude it without hopping onto MainActor.
    nonisolated static let notificationId = InsightSignalService.notificationIdPrefix + "weekly_digest"

    private let settings: InsightSignalSettings

    /// Optional instead of a `.shared` default argument — see `InsightSignalService.init`
    /// for why a MainActor singleton cannot sit in a default argument expression.
    init(settings: InsightSignalSettings? = nil) {
        self.settings = settings ?? .shared
    }

    /// Builds the digest body from weekly period points. Exposed for tests.
    /// Returns nil when the current week has no realized expenses (an empty
    /// digest is noise, not ritual).
    /// The percent against the previous week is there only when the week is over by `now`:
    /// a digest written on Tuesday would compare two days with seven and promise "-80%".
    nonisolated static func digestBody(weekPoints: [PeriodDataPoint], baseCurrency: String, now: Date = Date()) -> String? {
        let currentKey = InsightGranularity.week.groupingKey(for: now)
        guard let current = weekPoints.last(where: { $0.key == currentKey }) ?? weekPoints.last,
              current.expenses > 0 else { return nil }

        let weekLabel = InsightGranularity.week.headingLabel(for: current.key)
        let expensesText = Formatting.formatCurrencySmart(current.expenses, currency: baseCurrency)

        // Previous week for the comparison clause.
        let isWeekOver = current.key != currentKey
            || InsightGranularity.week.previousPeriodToDate(now: now)?.isWhole == true
        if isWeekOver, let idx = weekPoints.firstIndex(where: { $0.id == current.id }), idx > 0 {
            let previous = weekPoints[idx - 1]
            if previous.expenses > 0 {
                let pct = ((current.expenses - previous.expenses) / previous.expenses) * 100
                return String(
                    format: String(localized: "notification.weeklyDigest.body.withComparison"),
                    weekLabel, expensesText, String(format: "%+.0f%%", pct)
                )
            }
        }
        return String(
            format: String(localized: "notification.weeklyDigest.body.simple"),
            weekLabel, expensesText
        )
    }

    /// The next first day of the calendar's week at 09:00, strictly after `after`.
    nonisolated static func nextFireDate(after: Date, calendar: Calendar) -> Date? {
        var target = DateComponents()
        target.weekday = calendar.firstWeekday
        target.hour = 9
        target.minute = 0
        return calendar.nextDate(after: after, matching: target, matchingPolicy: .nextTime)
    }

    /// Re-schedules the digest for the next first day of the week, 09:00 with fresh content.
    /// Called after every insights recompute; safe to call repeatedly.
    func reschedule(weekPoints: [PeriodDataPoint], baseCurrency: String, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()

        guard settings.isEnabled, settings.weeklyDigestEnabled else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.notificationId])
            return
        }
        let auth = await center.notificationSettings().authorizationStatus
        guard auth == .authorized || auth == .provisional else { return }

        guard let body = Self.digestBody(weekPoints: weekPoints, baseCurrency: baseCurrency, now: now) else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.notificationId])
            return
        }

        let calendar = AppCalendar.current
        guard let fireDate = Self.nextFireDate(after: now, calendar: calendar) else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "notification.weeklyDigest.title")
        content.body = body
        content.sound = .default
        // From Ten, glad to sum the week up.
        if let art = TenNotificationArt.attachment(mood: .happy) {
            content.attachments = [art]
        }

        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: Self.notificationId, content: content, trigger: trigger)

        // Replace the pending digest (same identifier overwrites).
        do {
            try await center.add(request)
            Self.logger.debug("📬 [Digest] scheduled for \(fireDate, privacy: .public): \(body, privacy: .public)")
        } catch {
            Self.logger.warning("📬 [Digest] scheduling failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Immediately removes the pending digest (settings toggle turned off).
    func cancel() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.notificationId])
    }
}
