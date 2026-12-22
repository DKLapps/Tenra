---
status: ready
type: bug
priority: 3
size: s
created: 2026-12-23
updated: 2026-12-23
---
# Saving "Never" waits for iOS to list the pending notifications

Why: the edit form closes only after `stopSeries` returns, and its last step,
`SubscriptionNotificationScheduler.cancelNotifications(for:)`, waits for
`UNUserNotificationCenter.pendingNotificationRequests()`. When that service is slow, the
transaction and the series are already saved but the sheet stays open. In CI run 51144731775 the
wait outlasted the tests' 3000 polls: `neverStopsTheSeriesOnlyWhenSaved` and
`neverOnThePlannedChargeKeepsIt` failed with no error, while they take under a second in the
five other runs of that day. Inferred from the code and the timings, not reproduced.

Done when:
- the form closes once the edit and the stop are saved, however long the notification service takes;
- the stopped series' reminders are still cancelled, and a stop followed by an immediate resume
  keeps the resumed series' reminders;
- both tests pass without waiting for the notification service.

Notes: `TransactionStore+Recurring.swift` (`stopSeries`),
`SubscriptionNotificationScheduler.swift`, `TransactionEditCoordinator.swift`. The other callers
of `cancelNotifications(for:)` wait the same way.
