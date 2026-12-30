# Usage counts (analytics)

How far people get in the app and whether they come back, counted two ways: by Tenra's own
server, with no identifier (the founder's decisions of 2026-11-25,
[plan-sales.md](../plan-sales.md) §3-4), and by PostHog, by person under a random install id
(the founder's decision of 2026-12-10, [§PostHog](#posthog)). The plan that built it:
[plan-usage-events.md](../archive/plans/plan-usage-events.md).

## What is counted

`UsageEvents` (`Tenra/Services/Analytics/`) keeps two kinds of events:

- **Milestones**, sent **once per install** (the app remembers what it sent in UserDefaults
  `usage.sent`): `installed`, each onboarding step and its outcome, the first visit of each tab
  and of History, Settings, the paywall and Ten's wardrobe, own entries reaching 1, 5, 10 and 50,
  the evening reminder on, the notification answer, the first automatic capture, a Tenra widget on
  the phone, Ten opened, the first paywall's gate, a trial started, its renewal off, a trial paid,
  and the return days 1, 2, 3, 7, 14 and 30 plus "second week" (any day 7-13). Since each goes
  once, a milestone's count in an install week is the number of installs that reached it.
  **`path:<step>`**: when the first day goes further (`furthest0`), every step passed on the way
  is a milestone, skipped ones included (✕ in onboarding passes the rest of its steps), so these
  counts only fall along the path and the report's drop-off and retention bases add up to the
  installs. The onboarding step `capture` is no longer reached since 1.13: onboarding ends on
  `categories` (currency, account, categories, the trial offer, then Home). Own entries count the person's own records only (`TransactionStore.onOwnRecords` and
  `SpendingReminderPlan.isUserRecord`: no statement's rows, no series payments), kept in
  `usage.ownEntries`.
- **Counters**: opens (cold or warm), own records, the paywall's steps by gate and plan, Ten's
  questions and notices, Ten's moments, features used (once a day each: budget, goal, debt,
  loan, deposit, asset, CSV export, year review, voice, statement, Analytics), and the rating ask
  (`rating`: `asked` when Apple's window is requested, `settings` when «Оценить Tenra» is
  tapped; since 1.11).
- **Ten's outcomes** (no text, amount or name): `ten_turn` once per question, how it
  ended (`phone` for a record parsed on the phone, `answered`, or the failure: `consent`, `region`,
  `limit`, `offline` (no network), `dropped` (the connection lost or silent mid-turn), `busy`, `quota`, `pro_required`, `unavailable`, `refused`, `unsupported`,
  `too_long`, `failed`; `UsageTenTurn`); `ten_draft` `kind:status` for each card (`UsageTenDraftKind`:
  expense, income, transfer, budget, plan, … and `phone`; status `prepared`, `saved`, `undone`,
  `failed`, `edited` once per card; counted in `AgentDraftBook`); `ten_not_that` with the reason of
  a "Не то" report that reached the server (`wrong`, `misunderstood`, `not_done`, `other`).
- **The first-day funnel** (since 1.13): `open_via` says what opened the app when it was not its
  icon (`UsageOpenVia`, counted at the tap: `reminder`, `first_entry_nudge`, `digest`, `insight`,
  `wallet_review`, `subscription`, `import_reminder`, `notification`, `link_add`,
  `link_year_review`, `link_other`, `file`); an `open` with no `open_via` beside it came from the
  icon. `entry_form` follows the add form (`TransactionAddModal`): `opened`, `typed` (the first
  amount), `saved`, `invalid` (validation refused it), `closed` (left without saving), once each
  per showing. `hint` `<hint>:shown|lifted` follows the one-time spotlights (`UsageHint`:
  `home_categories`, `voice_stop`; `View.usageHint`; the server still takes `add_form_save` from
  TestFlight builds before "Save"). `nudge` `first_entry`:
  the reminder the day after install was scheduled (`FirstEntryNudge`, once).
- **The Analytics section** (since 1.13): `feature` `analytics` once a day it is
  opened; `insight_card` when a card opens its page, by the kind of card (`UsageInsightCard`:
  `balance_forecast`, `for_today`, `health_score`, `summary`, …), never its category, merchant or
  amount, once per opening (`View.usageOnce`); `insight_period` when a period is chosen (`week`,
  `month`, `quarter`, `year`, `all_time`).
- **`active_week`** (since 1.11): sent on the second open of an ISO week, so once a week per
  install that opens the app at least twice that week (`usage.weekOpens` keeps the week and its
  opens). Its count for a week is the number of such installs among those on 1.11 or later with
  the switch on; its day since install tells new installs (under 7 days) from kept ones. It
  carries no country: the split by country comes from RevenueCat's active customers.

Every event also carries the install week (`2026-W49`, ISO, from `usage.installedAt`), the day
since install, the plan (free, trial, pro, founder), a range of the record count, whether the
evening reminder and auto-capture are on, onboarding's outcome, the furthest step of the first
day (`furthest0`), the build, the iOS major version and the app language. Nothing else: no
amounts, names, texts, region, or identifier of the install, the person or the device.

A phone that used Tenra before 1.10 keeps its first day (`rating.installDate`) and sends no
`installed`; `app-stats` skips weeks without installs, so the first clean week is the one after
1.10 ships.

## Where it is called

The milestones sit next to the activation attributes sent to RevenueCat
(`ActivationAttributes`: onboarding, Ten opened), in `AppCoordinator` (own records), `TenraApp`
(the open and the return days, in onboarding too; an open counts after the app was in the
background, not after Face ID or a system sheet), `MainTabView` (tabs, widgets, the periodic
send), `PremiumManager` (paywall shown; the Pro phase, `UsageEvents.notePro`, compared with the
phase kept on the phone so a trial paid while the app was closed counts as converted), `PaywallSheet` (the paywall's outcomes), `SpendingReminder`,
`NotificationPermissionManager`, `WalletCaptureStore`, `AssistantViewModel.send`, `AgentDraftBook`,
`AssistantReplyReportSheet`, Ten's notices,
`TenMoments`, and `.usageFeature(_:)` / `.usageFirstScreen(_:)` (`Extensions/View+Usage.swift`)
on the feature screens. A new event is added to the server's list (`server/assistant/src/events.ts`)
and the app's enum (`UsageMilestone`, `UsageCounter`) in one commit: the server refuses a batch
with any value it does not know.

## Sending

A buffer of at most 500 (oldest dropped), at most 300 counters a day (milestones pass the cap),
batches of 100 to `POST /v1/events` 20 s after the app comes to the front, every 5 minutes while
it stays and when it leaves (`TenraApp`). Offline, timed out or rate limited, a batch waits; one
the server refuses three times in a row is dropped. The day since install is at most 400. Silent in unit
tests, UI tests and `-ScreenshotDemo` (`PremiumManager.isAutomatedRun`).

**The switch**: Settings › Privacy › "Anonymous usage statistics" (`usage.enabled`, on by
default). Off sends nothing and empties the buffer, and Ten's turns carry `stats: false`, so the
server does not count their labels either, and PostHog is opted out. The privacy policy ("How
far people get in the app", "Product analytics (PostHog)") describes all of it; the App Privacy
label needs, for Analytics, not linked, not tracking: Usage Data › Product Interaction,
Diagnostics › Crash Data and Other Diagnostic Data, Identifiers › Device ID (the random install
id), as `PrivacyInfo.xcprivacy` declares.

## Server and report

`POST /v1/events` (`server/assistant/src/events.ts`): no App Attest (it would give each install a
lasting key), every value checked against its list, a rate limit of 30 batches a minute keyed by
the address (never stored), one Analytics Engine point per event in `tenra_app_events`, on with
`APP_EVENTS = "on"`. Kept 90 days.

**Actions → Assistant server → `app-stats`** (`scripts/app_stats.py`, 28 days by default): the
funnel by install week, where people are lost on their first day (biggest loss first), who comes
back on each return day by the furthest step of day 0 and by the reminder and auto-capture, the
day of the first entry, the paywall by step, gate and plan, trials, features and opens, the rating
ask, the installs that open the app twice or more each ISO week (new and kept), and opens,
own entries, Ten's questions and `active_week` by days since install (0-6, 7-29, 30-89, 90+), and
how Ten's turns end (`ten_turn`), his cards by kind (`ten_draft`: prepared, saved, undone, failed,
edited, and the share kept) and the "Не то" reports by reason (`ten_not_that`). The
Saturday session reads it into the founder's dashboard "Tenra с запуска" and promotion-plan §6.
Its arithmetic is tested by `scripts/test_app_stats.py` in the server's test job.

## PostHog

[`ProductAnalytics`](../../Tenra/Services/Analytics/ProductAnalytics.swift) is the only file that
imports PostHog ([decision](../decisions/2026-12-10-posthog-product-analytics.md)).

- **Setup**: `AppDelegate` calls `configure()` before `PremiumManager.configure()`. The key and the
  host are Info.plist's `PostHogAPIKey` (the project's public `phc_…` key, made to ship inside the
  app) and `PostHogHost` (`https://us.i.posthog.com` or `https://eu.i.posthog.com`, the project's
  region; the project's key and `us` are set). An empty key leaves PostHog off. Silent in tests, UI tests and `-ScreenshotDemo`
  (`PremiumManager.isAutomatedRun`).
- **The person**: the SDK's random anonymous id, `personProfiles = .always`, never `identify()`.
  `PremiumManager` hands it to RevenueCat (`setPostHogUserID`), so RevenueCat's PostHog
  integration puts `rc_trial_started_event`, `rc_renewal_event`, `rc_cancellation_event`,
  `rc_expiration_event` and the rest (with revenue in USD) on the same person: churn and
  conversion by person, also for people who no longer open the app. It also aliases
  RevenueCat's app user id onto the person (`ProductAnalytics.linkPurchaseId`, once per id), so
  the `rc_*` events RevenueCat sent under `$RCAnonymousID:…` before the attribute reached it
  (people who started a trial on 1.10, which had no PostHog) join the same person. Purchases
  in TestFlight and the sandbox never reach PostHog (the integration has no sandbox key), so the
  link shows only with App Store purchases.
- **`renewal_off` means a person turned renewal off** since 1.13: a first payment that did not go
  through is the phase `trialUnpaid` and counts nothing here (RevenueCat's
  `rc_billing_issue_event` has it). Before 1.13 such payments are inside `renewal_off`.
- **Events**: every event `UsageEvents` queues is mirrored (`UsageEvents.append` →
  `ProductAnalytics.mirror`) under its wire name (`installed`, `onboarding`, `path`,
  `onboarding_done`, `first_screen`, `entries`, `entry`, `paywall`, `paywall_first`,
  `trial_started`, `renewal_off`, `converted`, `returned`, `open`, `active_week`, `feature`, `ten`,
  `moment`, `rating`, `insight_card`, `insight_period`, …) with `value`, `kind` (milestone or counter), `day_since_install`,
  `install_week`, `furthest_day0`; `paywall` also splits into `paywall_step`, `paywall_source`,
  `paywall_plan`, and `entry` carries `entry_type` (`expense`, `income` or `other`;
  `UsageEntryType`: a batch with an expense is an expense) and `entry_method` (`form`, `ten`,
  `voice`, `intent`, `wallet`, `other`; since 1.13: the saving path calls
  `UsageEvents.expectEntry` just before the save, valid for a minute and once), which only
  PostHog gets: the server's `entry` keeps its empty value. `entry_form` carries `entry_source`
  (`grid`, `quick` for a widget's category, `card` for Ten's first-entry card on Home, `category`, `asset`), PostHog only as well. Person properties on each: `plan`, `entries` (a range), `reminder`,
  `auto_capture`, `onboarding`, `app_language`, and since 1.13 how many accounts, deposits, loans,
  open debts and assets are kept (`kept_accounts`, `kept_deposits`, `kept_loans`, `kept_debts`,
  `kept_assets`: "0" to "4", then "5+"; PostHog only, left out until the data is loaded);
  `install_week` set once. The SDK adds
  `Application Installed / Opened / Backgrounded` and the app version, OS and device model.
- **Errors**: `app_error` with `area` (`AppErrorArea`: `transaction_add`, `transaction_edit`,
  `statement_import`, `receipt_scan`, `csv_import`, `backup_auto`, `backup_manual`,
  `backup_restore`, `voice`, `assistant`, `purchase`, `launch_database`, `launch_settings`,
  `launch_purchases`), the error's `error_domain`, `error_code`, `error_type` and a `reason` from
  code, each through `safeToken` (ASCII letters, digits, `._-:`, 80 at most). Never
  `localizedDescription`, which can quote the person's data. A new failure point adds a case to
  `AppErrorArea`. Crashes come as `$exception` on the next launch (crash autocapture).
- **Crashes need two things outside the code**: the project setting **Exception autocapture**
  (PostHog › Settings › Error tracking; the API's `autocapture_exceptions_opt_in`) must be on,
  because posthog-ios turns its crash reporter off as soon as the project's remote config says
  it is off, whatever `errorTrackingConfig.autoCapture` says; and the dSYMs must reach PostHog,
  or a crash's stack is raw addresses. The Tenra target's last build phase, "PostHog dSYMs"
  ([`scripts/posthog-upload-dsyms.sh`](../../scripts/posthog-upload-dsyms.sh)), uploads them in
  Release builds with hog (PostHog's CLI) through posthog-ios's `upload-symbols.sh`; it never
  fails the build (no hog, no login or a failed upload is a warning), which is also why the
  target has `ENABLE_USER_SCRIPT_SANDBOXING = NO`. In `testflight.yml` the job installs hog
  (`PostHog/setup-hog`, at a pinned version: an unpinned install broke on 2026-12-14) and logs in with its GitHub OIDC token; that needs a trusted workload in
  PostHog (project settings › Trusted workloads, added by an organization admin): provider GitHub
  Actions, repository `DKLapps/Tenra`, one claim `event_name` = `workflow_dispatch` (TestFlight
  runs only on demand, so the default "Pushes to a branch" preset, which `hog ci setup` also
  applies, never matches it), scope `error_tracking:write`. Uploaded symbols show under Error
  tracking › Configuration › Symbol sets.
- **Off**: no session replay, no screen views (UIKit names), no autocaptured taps, no surveys,
  no GeoIP. The Settings switch calls `setEnabled` (PostHog's opt-out, and the id is taken off
  RevenueCat).
- **In PostHog**: the dashboard «Tenra: воронки и удержание»
  (https://us.posthog.com/project/806327/dashboard/2485789), in three groups. Funnels: onboarding
  (`installed` → `onboarding` currency, account, categories → `onboarding_done` → `entries` 1 →
  `returned` 1, 14 days), install → first expense (`installed` → `entry` with `entry_type`
  `expense`, 14 days), the paywall (`paywall_step` shown → purchase_started → purchased, by
  `paywall_source`), install → paywall shown → `rc_trial_started_event` →
  `rc_trial_converted_event`, and trial → paid. Retention: `installed` → `Application Opened` by
  week and by day (14 days), the lifecycle of `Application Opened` (dormant = stopped opening), and
  churn (`rc_cancellation_event`, `rc_expiration_event` against new payments, by week). Errors:
  `app_error` by `area`, and people with `app_error` or `$exception` per day. «Первый день по
  версиям» (insight `TYvYTl6d`): install → first entry → next-day open by app version, the
  yardstick for 1.13 (1.11-1.12: first entry 38%, next-day open 7 of 25 with an entry, 0 of 37
  without). A new onboarding
  step or paywall step is added to its funnel there.
- **`ready`** (since 1.13): `PaywallSheet` logs it once per showing when RevenueCat's paywall,
  with its prices, is on screen. `shown` comes when the sheet opens, while it may still check the
  offerings; so `shown` → `closed` with no `ready` is a paywall closed before its prices showed
  (the check, or the "temporarily unavailable" state), and `ready` → `closed` one closed after.

## Tests

`ProductAnalyticsTests` (what an error event may carry, person properties, off in tests);
`UsageEventsTests` (once per install, return days, ISO weeks, `furthest0`, the day an event
happened, caps, the switch, silence, Pro transitions, failed sends, the wire's fields, safe
language and build, existing installs, own records, the turn's `stats`, tabs, the first-day
funnel's wire names, `UsageOpenVia`, `expectEntry`); `FirstEntryNudgeTests` (when the reminder
is scheduled, its time, what cancels it);
`server/assistant/test/events.test.ts` (the batch, unknown values, limits, off, rate limit, the
turn's flag).
