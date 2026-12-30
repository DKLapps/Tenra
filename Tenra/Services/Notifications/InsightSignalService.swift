//
//  InsightSignalService.swift
//  Tenra
//
//  Insights product audit 2026-07 — Phase C.
//  Diff engine turning freshly computed insights into local push notifications.
//
//  Benchmark-derived rules (docs/archive/insights-product-audit-2026-07-13.md):
//  - Push TRANSITIONS, not states: a signal id fires at most once per 7 days,
//    so a budget that stays overspent doesn't nag daily.
//  - Event signals (insights with a `signalKey`, e.g. a subscription price
//    increase keyed by series + new amount) fire ONCE per key: the same increase
//    never pushes again, including across relaunches and background refreshes.
//  - Global cap of 5 pushes per rolling week (anti notification-fatigue; 43% of
//    users disable notifications because of noise).
//  - At most 2 pushes per recompute, delivered inside a 09:00-21:00 window with
//    randomized spacing (deliveryDates) — no burst of banners, no night pushes.
//  - Only critical/warning severities are push-worthy; neutral/positive insights
//    stay in the in-app feed.
//  - Every signal kind is individually toggleable (InsightSignalSettings).
//

import Foundation
import UserNotifications
import os

// MARK: - Signal Kind

/// Push-worthy insight signal kinds. Raw values are stable — they key the
/// per-type settings toggles.
enum InsightSignalKind: String, CaseIterable, Sendable {
    case budgetOverspend
    case projectedOverspend
    case priceIncrease
    case lowProjectedBalance
    case spendingSpike
    case largeTransaction

    /// Settings-row label. Reuses the insight card title keys where they read
    /// naturally as a toggle label.
    var displayName: String {
        switch self {
        case .budgetOverspend:     return String(localized: "insights.budgetOver")
        case .projectedOverspend:  return String(localized: "insights.projectedOverspend")
        case .priceIncrease:       return String(localized: "insights.priceIncrease")
        case .lowProjectedBalance: return String(localized: "settings.insightSignals.lowBalance")
        case .spendingSpike:       return String(localized: "insights.spendingSpike")
        case .largeTransaction:    return String(localized: "insights.largeTransaction")
        }
    }

    /// Something out of the ordinary rather than a slow drift: Ten looks surprised on its
    /// message and notification, worried otherwise.
    var isSurprise: Bool {
        self == .spendingSpike || self == .largeTransaction
    }

    /// Maps a computed insight to its signal kind. Nil = not push-worthy.
    /// Severity gates encode the "is this worth interrupting for" thresholds.
    nonisolated static func from(_ insight: Insight) -> InsightSignalKind? {
        guard insight.severity == .critical || insight.severity == .warning else { return nil }
        switch insight.type {
        case .budgetOverspend:           return .budgetOverspend
        case .projectedOverspend:        return .projectedOverspend
        case .subscriptionPriceIncrease: return .priceIncrease
        case .projectedBalance:          return .lowProjectedBalance
        case .spendingSpike:             return .spendingSpike
        case .largeTransaction:          return .largeTransaction
        default:                         return nil
        }
    }
}

// MARK: - Service

@MainActor
final class InsightSignalService {
    static let shared = InsightSignalService()

    private static let logger = Logger(subsystem: "Tenra", category: "InsightSignalService")

    struct FiredRecord: Codable, Equatable, Sendable {
        let id: String
        let date: Date
        /// `true` = event record: `id` is an `Insight.signalKey`, kept for
        /// `eventDedupWindow`. `nil` = state record keyed by the insight id (7 days).
        /// Optional so history written before 2026-10 still decodes.
        var isEvent: Bool? = nil
    }

    /// One signal id fires at most once per this window.
    nonisolated static let dedupWindow: TimeInterval = 7 * 24 * 3600
    /// An event signal fires once per `signalKey`; its record is kept this long. A price
    /// increase is visible for 30 days only, so the same increase never pushes again.
    nonisolated static let eventDedupWindow: TimeInterval = 365 * 24 * 3600
    /// Hard ceiling on pushes per rolling week across all signal kinds.
    nonisolated static let weeklyCap = 5
    /// Ceiling per single recompute. After a multi-day absence the weekly budget
    /// is fully replenished AND several signals flip at once (catch-up recurring
    /// tx push budgets over, dedup records expired) — without this cap the first
    /// recompute after launch dumped up to 5 pushes back-to-back.
    nonisolated static let perRunCap = 2
    /// Delivery window: signals are only delivered between these local hours.
    /// A signal falling outside is moved to the next morning slot.
    nonisolated static let deliveryWindowStartHour = 9
    nonisolated static let deliveryWindowEndHour = 21
    /// Morning slot = 09:00 + random 0...90 min, so post-night deliveries do not
    /// all land at exactly 09:00 (subscription reminders and digest live there).
    nonisolated static let morningJitterMinutes = 90
    /// Random spacing between pushes selected in the same run.
    nonisolated static let minRunSpacing: TimeInterval = 2 * 3600
    nonisolated static let maxRunSpacing: TimeInterval = 4 * 3600
    nonisolated static let historyKey = "insightSignals.history"
    /// Notification identifier prefix — AppDelegate routes taps on it to the Analytics tab.
    nonisolated static let notificationIdPrefix = "insightSignal_"

    private let defaults: UserDefaults
    private let settings: InsightSignalSettings

    /// `settings` is optional rather than defaulting to `.shared` directly: default
    /// argument expressions are evaluated in the *caller's* isolation, so a
    /// MainActor-isolated singleton in that position warns (and is an error in the
    /// Swift 6 language mode). Resolving inside the initializer keeps the same behavior.
    init(defaults: UserDefaults = .standard, settings: InsightSignalSettings? = nil) {
        self.defaults = defaults
        self.settings = settings ?? .shared
    }

    // MARK: - Pure selection core (unit-tested)

    /// Selects which insights should fire a push right now, given the enabled
    /// kinds and the fire history. Pure — no I/O, no clock.
    nonisolated static func selectSignals(
        from insights: [Insight],
        enabledKinds: Set<InsightSignalKind>,
        history: [FiredRecord],
        now: Date
    ) -> [Insight] {
        guard !enabledKinds.isEmpty else { return [] }
        let windowStart = now.addingTimeInterval(-dedupWindow)
        let recent = history.filter { $0.date > windowStart }
        let recentIds = Set(recent.map(\.id))
        let eventWindowStart = now.addingTimeInterval(-eventDedupWindow)
        let firedEventKeys = Set(
            history.filter { $0.isEvent == true && $0.date > eventWindowStart }.map(\.id)
        )
        let budget = max(0, min(perRunCap, weeklyCap - recent.count))
        guard budget > 0 else { return [] }

        return Array(
            insights
                .compactMap { insight -> Insight? in
                    guard let kind = InsightSignalKind.from(insight),
                          enabledKinds.contains(kind) else { return nil }
                    // Event signals: once per key. State signals: once per 7 days per id.
                    if let key = insight.signalKey {
                        guard !firedEventKeys.contains(key) else { return nil }
                    } else {
                        guard !recentIds.contains(insight.id) else { return nil }
                    }
                    return insight
                }
                .sorted { $0.severity.sortOrder < $1.severity.sortOrder }
                .prefix(budget)
        )
    }

    // MARK: - Fire history bookkeeping (pure, unit-tested)

    /// The record written when `insight` is scheduled: keyed by its `signalKey` (event,
    /// kept for `eventDedupWindow`) or by its id (state, kept for `dedupWindow`).
    nonisolated static func firedRecord(for insight: Insight, at date: Date) -> FiredRecord {
        if let key = insight.signalKey {
            return FiredRecord(id: key, date: date, isEvent: true)
        }
        return FiredRecord(id: insight.id, date: date)
    }

    /// Records still in force at `now`; older ones are dropped when history is written.
    nonisolated static func retainedHistory(_ history: [FiredRecord], now: Date) -> [FiredRecord] {
        history.filter { record in
            let window = record.isEvent == true ? eventDedupWindow : dedupWindow
            return record.date > now.addingTimeInterval(-window)
        }
    }

    /// Before 2026-10 a price increase was recorded under its plain insight id and pushed
    /// again 7 days later. Re-keys such a record to the insight's current `signalKey`
    /// (same date, so the weekly cap does not count it twice), so an increase pushed
    /// before the update does not push once more under its new key.
    nonisolated static func migratingLegacyEventRecords(
        _ history: [FiredRecord],
        insights: [Insight]
    ) -> [FiredRecord] {
        var keyByInsightId: [String: String] = [:]
        for insight in insights {
            if let key = insight.signalKey { keyByInsightId[insight.id] = key }
        }
        guard !keyByInsightId.isEmpty else { return history }
        return history.map { record -> FiredRecord in
            guard record.isEvent != true, let key = keyByInsightId[record.id] else { return record }
            return FiredRecord(id: key, date: record.date, isEvent: true)
        }
    }

    /// The same line as `notificationBody` with every amount as dots, for a message shown while
    /// "hide amounts" is on (AssistantNotice.hiddenBody).
    nonisolated static func hiddenNotificationBody(for insight: Insight) -> String {
        var parts: [String] = []
        let subtitle = insight.hiddenSubtitle ?? insight.subtitle
        if !subtitle.isEmpty { parts.append(subtitle) }
        var metricPart = insight.metric.currency.map { Formatting.hiddenAmount(currency: $0) } ?? insight.metric.formattedValue
        if let pct = insight.trend?.changePercent, abs(pct) >= 1 {
            metricPart += String(format: " (%+.0f%%)", pct)
        }
        parts.append(metricPart)
        return parts.joined(separator: " · ")
    }

    /// Notification body composed from the already-localized insight fields —
    /// no per-kind notification strings needed.
    nonisolated static func notificationBody(for insight: Insight) -> String {
        var parts: [String] = []
        if !insight.subtitle.isEmpty { parts.append(insight.subtitle) }
        var metricPart = insight.metric.formattedValue
        if let pct = insight.trend?.changePercent, abs(pct) >= 1 {
            metricPart += String(format: " (%+.0f%%)", pct)
        }
        parts.append(metricPart)
        return parts.joined(separator: " · ")
    }

    // MARK: - Delivery window scheduling (pure, unit-tested)

    /// Returns `count` delivery dates: the first is `now` when inside the
    /// 09:00-21:00 window (otherwise the next morning slot), each subsequent one
    /// is 2-4 h after the previous, overflowing past 21:00 into the next morning.
    /// Pure given an injected RNG - tests pass a seeded generator.
    nonisolated static func deliveryDates(
        count: Int,
        now: Date,
        calendar: Calendar = .current,
        rng: inout some RandomNumberGenerator
    ) -> [Date] {
        guard count > 0 else { return [] }
        var dates: [Date] = []
        dates.reserveCapacity(count)
        var cursor = now
        for index in 0..<count {
            var candidate: Date
            if index == 0 {
                candidate = isInsideWindow(now, calendar: calendar)
                    ? now
                    : nextMorningSlot(after: now, calendar: calendar, rng: &rng)
            } else {
                let spacing = TimeInterval.random(in: minRunSpacing...maxRunSpacing, using: &rng)
                candidate = cursor.addingTimeInterval(spacing)
                if !isInsideWindow(candidate, calendar: calendar) {
                    candidate = nextMorningSlot(after: candidate, calendar: calendar, rng: &rng)
                }
            }
            dates.append(candidate)
            cursor = candidate
        }
        return dates
    }

    private nonisolated static func isInsideWindow(_ date: Date, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= deliveryWindowStartHour && hour < deliveryWindowEndHour
    }

    /// 09:00 + 0...90 min jitter on the next day whose window start is still ahead
    /// of `date` (05:00 resolves to the SAME day's morning). Uses
    /// `bySettingHour:minute:second:of:` (exact local wall-clock time) rather than
    /// `startOfDay + 9h` — the latter is an absolute time offset that lands on
    /// 08:00 or 10:00 local on a DST-transition day.
    private nonisolated static func nextMorningSlot(
        after date: Date,
        calendar: Calendar,
        rng: inout some RandomNumberGenerator
    ) -> Date {
        let today = calendar.startOfDay(for: date)
        var windowStart = calendar.date(
            bySettingHour: deliveryWindowStartHour, minute: 0, second: 0, of: today
        ) ?? date
        if date >= windowStart {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: today) ?? today
            windowStart = calendar.date(
                bySettingHour: deliveryWindowStartHour, minute: 0, second: 0, of: nextDay
            ) ?? windowStart
        }
        let jitterSeconds = Int.random(in: 0...(morningJitterMinutes * 60), using: &rng)
        return windowStart.addingTimeInterval(TimeInterval(jitterSeconds))
    }

    // MARK: - Eligible set (stale-pending cancellation)

    /// Ids of insights that would currently qualify as signals (severity gate +
    /// enabled kind), IGNORING dedup history - a signal already scheduled is in
    /// history by design, yet must stay pending as long as it still qualifies.
    /// Pending ids outside this set are cancelled by `processInsights`.
    nonisolated static func eligibleSignalIds(
        from insights: [Insight],
        enabledKinds: Set<InsightSignalKind>
    ) -> Set<String> {
        Set(insights.compactMap { insight in
            guard let kind = InsightSignalKind.from(insight),
                  enabledKinds.contains(kind) else { return nil }
            return insight.id
        })
    }

    /// Ids of pending signal requests to cancel: prefixed requests whose insight id
    /// no longer qualifies. The weekly digest shares the prefix (tap routing) but is
    /// NOT a signal — never cancel it here.
    nonisolated static func staleSignalRequestIds(
        pendingIds: [String],
        eligibleIds: Set<String>
    ) -> [String] {
        pendingIds.filter { requestId in
            guard requestId.hasPrefix(notificationIdPrefix),
                  requestId != WeeklyDigestScheduler.notificationId else { return false }
            return !eligibleIds.contains(String(requestId.dropFirst(notificationIdPrefix.count)))
        }
    }

    // MARK: - Processing

    /// Diffs freshly computed insights against the alert history, cancels pending
    /// signals that no longer qualify, and schedules new critical/warning signals
    /// at organic times inside the 09:00-21:00 delivery window. Call after every
    /// insight recompute (foreground or BGAppRefresh) - dedup, the weekly cap and
    /// the per-run cap make repeated calls safe.
    ///
    /// `rewritingPending`: the date and amount formats changed before this pass started
    /// (`InsightsViewModel.takesPendingSignalRewrite`), so the signals already scheduled take
    /// these insights' text, at the times they had.
    func processInsights(_ insights: [Insight], now: Date = Date(), rewritingPending: Bool = false) async {
        let center = UNUserNotificationCenter.current()
        let auth = await center.notificationSettings().authorizationStatus
        guard auth == .authorized || auth == .provisional else {
            Self.logger.debug("🔔 [Signals] notifications not authorized — skipped")
            return
        }

        // Cancel scheduled-but-undelivered signals that no longer qualify
        // (signal left critical/warning, or its kind was toggled off). Their
        // history records stay - a flapping signal must not re-push.
        let enabledKinds = settings.enabledKinds
        let pendingIds = await center.pendingNotificationRequests().map(\.identifier)
        let eligible = Self.eligibleSignalIds(from: insights, enabledKinds: enabledKinds)
        let stale = Self.staleSignalRequestIds(pendingIds: pendingIds, eligibleIds: eligible)
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
            Self.logger.debug("🔔 [Signals] cancelled \(stale.count) stale pending signal(s)")
        }
        if rewritingPending {
            await rewritePending(from: insights, center: center)
        }

        let storedHistory = loadHistory()
        let migratedHistory = Self.migratingLegacyEventRecords(storedHistory, insights: insights)
        if migratedHistory != storedHistory { saveHistory(migratedHistory) }

        let selected = Self.selectSignals(
            from: insights,
            enabledKinds: enabledKinds,
            history: migratedHistory,
            now: now
        )
        guard !selected.isEmpty else { return }

        var rng = SystemRandomNumberGenerator()
        let fireDates = Self.deliveryDates(count: selected.count, now: now, rng: &rng)

        // Prune expired records while we're writing anyway.
        var history = Self.retainedHistory(migratedHistory, now: now)
        for (insight, fireDate) in zip(selected, fireDates) {
            let content = Self.content(for: insight)
            // Near-immediate dates deliver now; future ones get a calendar trigger
            // so they survive the app being suspended or relaunched.
            let trigger: UNNotificationTrigger?
            if fireDate.timeIntervalSince(now) < 60 {
                trigger = nil
            } else {
                let comps = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute], from: fireDate
                )
                trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            }
            let request = UNNotificationRequest(
                identifier: Self.notificationIdPrefix + insight.id,
                content: content,
                trigger: trigger
            )
            do {
                try await center.add(request)
                history.append(Self.firedRecord(for: insight, at: now))
                Self.logger.debug("🔔 [Signals] scheduled '\(insight.id, privacy: .public)' for \(fireDate, privacy: .public)")
            } catch {
                Self.logger.warning("🔔 [Signals] failed to schedule '\(insight.id, privacy: .public)': \(error.localizedDescription, privacy: .public)")
            }
        }
        saveHistory(history)
    }

    /// A signal's notification: the insight's title and line, from Ten.
    private static func content(for insight: Insight) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = insight.title
        content.body = notificationBody(for: insight)
        content.sound = .default
        // From Ten: worried, or surprised at something out of the ordinary.
        let surprise = InsightSignalKind.from(insight)?.isSurprise == true
        if let art = TenNotificationArt.attachment(mood: surprise ? .surprised : .worried) {
            content.attachments = [art]
        }
        return content
    }

    /// The signals still to come, with the text of the same insight from this pass (its
    /// amounts and dates in the current formats) and the trigger they were scheduled with.
    /// History and the caps are untouched: nothing new is pushed.
    private func rewritePending(from insights: [Insight], center: UNUserNotificationCenter) async {
        let byRequestId = Dictionary(
            insights.map { (Self.notificationIdPrefix + $0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var rewritten = 0
        for request in await center.pendingNotificationRequests() {
            guard request.identifier != WeeklyDigestScheduler.notificationId,
                  let insight = byRequestId[request.identifier] else { continue }
            let replacement = UNNotificationRequest(
                identifier: request.identifier,
                content: Self.content(for: insight),
                trigger: request.trigger
            )
            if (try? await center.add(replacement)) != nil { rewritten += 1 }
        }
        Self.logger.debug("🔔 [Signals] rewrote \(rewritten) pending signal(s) in the new formats")
    }

    // MARK: - History persistence

    private func loadHistory() -> [FiredRecord] {
        guard let data = defaults.data(forKey: Self.historyKey),
              let records = try? JSONDecoder().decode([FiredRecord].self, from: data) else { return [] }
        return records
    }

    private func saveHistory(_ records: [FiredRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: Self.historyKey)
    }
}
