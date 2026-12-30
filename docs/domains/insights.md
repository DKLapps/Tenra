# Insights Domain

Operational guide for `InsightsService` (`Services/Insights/`) and the insight notifications
(`Services/Notifications/`). Per-metric formulas, windows and severities: §Metric catalogue.

## Architecture

`InsightsService` is a **`nonisolated final class`**: it opts out of the default MainActor
isolation and runs on a background thread via `Task.detached` in `InsightsViewModel`.

### File layout

`InsightsService.swift` (granularity API, period data points, category deep dive,
`PreAggregatedData`, shared helpers) plus 9 domain extensions: `+Spending`, `+Income`,
`+Budget`, `+Recurring`, `+CashFlow`, `+Wealth`, `+Savings`, `+Forecasting`, `+HealthScore`.
Next to them: `BackgroundInsightsRefresher` (§Signal notifications) and
`HealthRecommendationBuilder`.

## DataSnapshot Pattern

`DataSnapshot` is a `Sendable` struct that bundles MainActor-isolated data: transactions, categories, recurringSeries, accounts, `balanceFor` closure.

- Built on MainActor before `Task.detached`
- Threaded through entire computation chain
- ⚠️ **No `transactionStore` access in extension methods** — all data comes via parameters (snapshot fields). Adding new generators must follow this pattern.

## Accounts outside the total balance

⚠️ Money of an account with `includeInBalance == false` is in none of these figures: its income and
expenses, its series, and the next payment of a loan last paid from it. One filter does it,
[`CountedMoney`](../../Tenra/Services/Transactions/CountedMoney.swift), applied where the snapshot is
built (`InsightsViewModel`, `BackgroundInsightsRefresher`), never in a generator. Transfers stay: they
date an account's last use. The same filter is behind Home (summary card, its gradient, category
tiles), the limits and the totals in Categories, a category's and a merchant's screen, the year in
review, the widget's "spent today", Siri's answer and Ten's totals (`FinanceToolkitCompute.matching`,
unless asked for that account), so they name one number. History and an account's screen keep every
row, and so do the lists on a category's and a merchant's screen. The category totals are kept in
the database: how they follow the toggle is in [categories.md](categories.md). Pinned by
`CountedMoneyTests` and `CountedMoneyEverywhereTests` (one amount in nine places); the owner's
decision is [2026-12-30](../decisions/2026-12-30-uncounted-accounts-spending.md).

## The screen

`InsightsView`, since 1.13 ([plan](../archive/plans/2026-12-30-analytics-screen.md)), around three questions:
how the period goes, whether the money lasts until payday, what is worth a look. Top to bottom:

| Section | What it says | Follows the period menu |
|---|---|---|
| `PeriodOverviewSection` | Expenses, income or the difference by today against the same day of the period before; both day by day in one chart (DesignKit's `OverlayLineChart`), a dotted way to the month's projected end; ready questions to Ten. All time: its months as bars. The amount opens `InsightsSummaryDetailView(focus:)` | yes |
| `UntilPaydayCard` | How much can go out a day until the next income, and whether what usually goes out lasts till then | no |
| `YearReviewLink` | 15 December to 31 January (§Year in review) | no |
| `AttentionSection` | At most three `AttentionItem`s, or one calm line | no |
| `WhereMoneyWentSection` | Categories, shops, weekdays: the top five with a bar and the difference with the same days of the period before | yes |
| `ReserveSection` | The health score with what raises it most (`HealthRaise`), the cushion, the net worth | no |
| `AllFiguresSection` | The rest as a list (`AllFiguresSection.types`) | no |

- **Every generator still runs**: the insights that have no place on the screen (`mom_spending`,
  `income_growth`, `net_cashflow`, `avg_daily`, `spending_forecast`, `projected_balance`,
  `wealth_growth`, `subscription_growth`) feed Ten and the signals, and the first five are what the
  chart itself says. An insight is on the screen once: a new one goes into one of the sections above.
- **What does not follow the period** reads `InsightsViewModel.steadyInsights`: the month's.
- **`PeriodOverview`** (pure, off the main actor, one per granularity but all time, built in the pass):
  running totals of each day, for each day the previous period by the same day
  (`previousPeriodToDate`; empty when that period was not recorded from its first day), what each
  category and merchant took by then, and for the month its end (`InsightsService.monthProjection`,
  the figure of `spending_forecast`), from 14 days of records. Income and the difference have a
  projected end only when more income is known to come.
- **"Worth a look"** (`AttentionItem.items`): a limit passed, a category above usual, a price that
  rose, a limit at risk, a category that keeps rising, a check that grew, in that order; each
  category, subscription or shop once. Its figures come from the insights (`Insight.subject` holds
  what an insight is about and the figure it is compared with), so a push names the same ones.
- **The buttons** (`AttentionItem.Action`) open and change nothing by themselves: "Set a limit" the
  category's form with a limit to start from (`suggestedLimit`: an ordinary month, rounded up),
  "Change the limit" the same form, "Open subscription" its screen. **"It's fine"**
  (`AttentionDismissals`, on the phone, cleared with the data) hides the card until a new reason: a
  limit's or the month's next period, a price above the answered one, a category or a check that grew
  by another tenth. The push about it stays quiet as well (`audible`, in both places that hand insights
  to `InsightSignalService`).
- **The first week** (`recordedDays` < 7): `FirstDaysSection` in place of the sections: the sums since
  the first record, the categories without comparisons (under Expenses), when the rest comes, and the question about
  payday. No period menu. The soft paywall on the tab waits for the first conclusions too (`TabViews`).
- **Pages** open by value: an `Insight`, or an `InsightsPage` (`.summary`, `.healthScore`, `.balance`,
  `.category(key)`, `.merchant(name)`, `.subscription(seriesId)`, `.whatIf`, `.weekReview`), whose
  destinations stand outside the part a format change rebuilds.
- **A merchant's row** opens its screen (`MerchantDetailView`; a brand by one of its points), as a
  category's row opens the category.
- **Ready questions** open Ten with `AssistantTopic.question(text)`, asked at once.
- The available balance opens `total_wealth` under the row's own title (`InsightDetailView(insight:currency:title:)`):
  its total is computed from the SAME account filter as `availableBalance` (`!isLoan && includeInBalance`).
- `InsightsService.cumulativeBalancePoints(_:endingBalance:)` is **the** running-wealth derivation, for
  the wealth insight's chart (pinned by `CumulativeBalancePointsTests`). Don't re-implement that walk.

**Until payday** ([intents.md](intents.md) §For today) is the only insight not built by
`InsightsService`: its figure is Ten's forecast, which runs on the main actor, so the card builds an
`Insight` of type `.dailyAllowance` itself and opens it in `InsightDetailView` (the formula card, then
`InsightAllowancePaymentsList` and a button to "Upcoming payments", [recurring.md](recurring.md)). The
usual day beside it is `everydayPace`, the chart's own. Someone without a repeating income names a
payday (`PaydaySheet`, `AppSettings.payday`, a day of the month): it moves the horizon and records nothing.

**"What if…"** (`WhatIfView`, `InsightsPage.whatIf`, from the card's button): a slider for the daily pace,
purchases and income tried on (never recorded), the money until payday as a line with a step at each
payment against "if nothing changes". `WhatIfForecast` counts from the same `DailyAllowance.Value`, so
Ten's `forecast_balance` with `spend_per_day` and `extra_changes` gives the same `left_at_this_pace`
(`AgentForecastTests.theSliderAndTenAgree`). "Keep to … a day" writes `AppSettings.spendingGoal`
(`SpendingGoal`: the pace, its currency, the day it ends): the card and the widget show it large, with
how much there is to spend under it, until payday, another base currency or "Remove the goal".

Pinned by `WhatIfForecastTests`, `AnalyticsScreenTests`, `AttentionDismissalsTests`, `DailyAllowanceTests`.

### The week's review

In the first three days of a week (`AppCalendar`), "The week in review" is the last of the three cards of
"Worth a look" (`WeekReviewCard`), when last week had purchases far above the usual. `WeekReview.make` (pure,
in the pass) compares each with what came before that week, over 90 days: the merchant's visits (3 or more:
twice their median), else its category's purchases (three times), else everything (10 or more: four times),
and only when the difference is over 3 % of a month's spending. Repeating payments, loan payments and
purchases already marked are not asked about. `WeekReviewAnswers.remaining` leaves out what this week was
answered or skipped and what the two cards above name already, and asks at most four.

- **"One-off"** sets `Transaction.isOneOff` (CoreData v20, `TransactionStore.setOneOff`): the purchase stays
  in every sum of what was spent, in budgets and in the categories; nothing predicts from it: the usual day
  (`everydayPace`: the chart's end, "Until payday", "What if…", Ten), the ordinary month of the balance
  forecast (`everydayMonth`), a limit's pace (`projectedSpent`) and the limit suggested, a category above usual,
  the average check, "By day" and the large expense.
- **"It happens often"** changes no record: the place is remembered with that amount and asked about again only
  over 10 % above it.
- **Taking it back**: the last page of the review lists what was marked, and the form of a marked purchase has a
  "One-off purchase" switch. The last page also says the usual day before and after.
- The questions are taken when the page opens (`WeekReviewView`), so an answer does not change the ones on it.
  Every `Transaction` made from another one passes `isOneOff` on.

Pinned by `WeekReviewTests` (the plan's example, the mark and its undo, a v19 store) and
`BulkTransactionPersistenceTests.theOneOffMarkIsKeptInCoreData`.

## Balances are in each account's currency

`DataSnapshot.balanceFor` gives an account's balance in **its own** currency (BalanceCoordinator).
A sum across accounts (available balance, money on accounts, net worth, the emergency fund, the
projected balance, the health score's cushion, idle money) converts each one first through
`InsightsService.baseBalance(of:balanceFor:baseCurrency:)` / `toBase(_:currency:baseCurrency:)`;
a row of one account keeps its own currency.

## Money bucket classification (income vs expense)

⚠️ **Never write a bare `tx.type == .expense` / `== .income` in an Insights aggregation.**
Use `InsightsService.moneyBucket(_:)`, which delegates to the canonical
`TransactionType.summaryContribution(isFuture:)` (CLAUDE.md ⚠️ #11) — the same rule the
Home and History summary cards use:

- `.loanPayment` / `.loanEarlyRepayment` → **expense**
- `.depositInterestAccrual` → **income**
- `.internalTransfer`, `.depositTopUp`, `.depositWithdrawal` → neither

`filterService.filterByType(_:type:)` matches the raw type and must NOT be used for the
expense/income slice.

Realized-vs-future is **not** decided by `moneyBucket` — every call site keeps its own
`LedgerPolicyRule.isRealized` gate.

### Synthetic categories: `InsightsService.categoryKey(for:)`

Two transaction types have no usable `category` string, so they get locale-independent
synthetic keys (both rendered through `CategoryDisplay.displayName`):

| Type | Key | Why |
|---|---|---|
| `.loanPayment` / `.loanEarlyRepayment` | `TransactionType.loanPaymentCategoryName` | `category` is empty (UI infers the label from the type) |
| `.depositInterestAccrual` | `TransactionType.depositInterestCategoryName` | `category` stores a *localized* string, so a locale change would split the income source in two |

Without the keys, loan payments would land in the expense total but vanish from the category
breakdown (per-category sum ≠ total). A loan payment tagged with a real user category **still**
maps to the synthetic key: `TransactionStore`'s category aggregates count `expenseAmount` for
`type == .expense` only (rule C-6), so folding it into a user category would desync Insights
budget figures from the Categories screen.

`CategoryBreakdownItem.categoryName` and `InsightDeepDiveView.categoryName` carry the **raw**
key (it drives the deep-dive lookup) — localize at render time with `CategoryDisplay`, or with
`InsightsService.categoryLabel(for:)` when the service builds a card subtitle.

**Icon/tint** — synthetic categories have no `CustomCategory`, so
`InsightsService.syntheticCategoryStyle(for:)` supplies one (`creditcard.fill` /
`TransactionDisplayHelper.loanPaymentColor`, `percent` / income tint), mirroring
`CategoryStyleCache.systemTypeStyle` so a loan payment looks the same in Insights as in the
transaction list (both read the one loan colour; pinned by `CategoryStyleCacheTests`). Every
`CategoryBreakdownItem` builder falls back to it: `cat?.iconSource ?? synthetic?.icon`.

**Deep dive** — `InsightsService.DeepDiveGrouping.forCategory(_:)` decides what a drill-down
breaks a category into: user categories → subcategories, `"Loan Payment"` → the loan account of
each payment (`targetAccountId`), `"Deposit Interest"` → the deposit that paid it (`accountId`).
Account groupings key on the account **id** (one row per id: a renamed account keeps one row,
under its latest name), so `SubcategoryBreakdownItem.id` is an account id
there and `InsightsViewModel.categoryDeepDivePages` fills `iconSource` from
`transactionStore.accountById` (the nonisolated builder can't read account icons).
`InsightDeepDiveView` then renders the account logo instead of a colour dot and recolors its orb
slices with each logo's dominant colour via `DominantColorExtractor` — the same async resolve
`heroAccentGlow` and `WealthOrbSection` use. `InsightsService.categoryDeepDivePeriods` filters on the
money bucket of the breakdown it opens from (`.expense` for spending, `.income` for income sources —
an income and an expense category may share a name), so income categories drill down too;
`InsightsView` therefore enables the drill-down closure for `.income` insights as well and passes
`isExpenseContext: false`, which selects the income bucket and colors a rise green in the comparison card.

Pinned by `InsightsMoneyBucketTests` and `CategoryDeepDivePeriodsTests`.

## PreAggregatedData

One O(N) pass (`PreAggregatedData.build`) builds: monthly totals, category-month expenses,
`categoryTotals` (all-time per category), `txDateMap`, `firstDate` / `lastDate`,
`accountTransactionCounts`, `lastAccountDates`, `seriesMonthlyEquivalents`, and `fxStale`
(a cross-currency tx was skipped on a cold FX cache; the view model recomputes when rates land).

All generators use O(M) dictionary lookups against this struct.

⚠️ **Piggyback rule**: Add fields to `PreAggregatedData.build()` O(N) loop — never add separate O(N) loops when one already exists.

### `seriesMonthlyEquivalents` map

Pre-computed `[seriesId: monthlyEquivalent]` map built once in `PreAggregatedData.build(…, recurringSeries:)`. Generators (HealthScore, Recurring growth, Forecasting) pass it via `seriesMonthlyEquivalent(_:baseCurrency:cache:)` to skip per-series `CurrencyConverter.convertSync` calls.

⚠️ **When adding a new generator that calls `seriesMonthlyEquivalent`, always pass `cache: preAggregated?.seriesMonthlyEquivalents`**.

### `filterByTimeRange(_:start:end:txDateMap:)` overload

Legacy MoM paths (Spending/Income) and `computeMonthlyPeriodDataPoints` accept an optional `txDateMap` to skip date parsing. Always thread `preAggregated?.txDateMap` through new generators that filter by date range.

`filterService.filterByTimeRange` without txDateMap is expensive (~16μs/tx due to DateFormatter) — use `txDateMap` inline filter when available.

## Static Helpers

Three top-level computation entry points:
- `computeMonthlyTotals`
- `computeLastMonthlyTotals`
- `computeCategoryMonthTotals`

All return lightweight value-type structs (`InMemoryMonthlyTotal`, `InMemoryCategoryMonthTotal`).

## Year in review

A calendar year in Tenra, page by page on the whole screen ([plan-release-1.9.md](../archive/plans/plan-release-1.9.md)
§3). Shown from 15 December (the year that is ending) to 31 January (the one just ended),
`YearReviewWindow`; nothing for someone with fewer than 30 records in the year or 30 days of
history. Free, like Analytics (owner's decision, 2026-11-24: never behind the paywall).

- **Computing** (`Services/Insights/YearReview.swift`): `YearReviewBuilder.build` is a pure
  function of plain values, by the feed's money rules: realized rows of the year only, income
  and expenses by `moneyBucket`, the base currency through a pinned `RateSnapshot` (a row without
  a rate is skipped and flags `usedStaleFallback`), loan payments and interest under their
  synthetic keys (`categoryKey`). Records (the habit) leave out a series' charges and deposit
  interest (`isRecord`). Merchants as the "Top merchant" insight finds them
  (`normalizedMerchant`, the person's brands and links, `MerchantBrands`), only from three.
  `isEligible` checks the thresholds in one light pass, for Ten's message.
- **Loading** (`YearReviewLoader`): the build runs off the main actor on a snapshot of the store
  and is kept until its key changes: the year, `mutationVersion`, the series, the categories'
  and the rates' versions, the base currency, the brands and the day.
- **Pages** (`YearReviewPage`): cover, income and expenses, months (bars; the busiest month and
  the calmest complete one), top five categories, top three merchants, subscriptions, the habit
  (records, days, the longest run), the biggest one-off expense, the finale. A page with nothing
  to show is left out.
- **Screens** (`Views/Insights/`): `YearReviewView` (the pages as stories, always dark: a paging
  scroll, each page with its own still aurora, small pools of colour on black,
  `YearReviewPalette`, the next one fading in under the finger as far as the swipe has gone,
  `YearReviewAurora`; a soft edge under the bars; the title "Итоги года 2026"; a page's content rises in the first time it
  comes up; DesignKit parts: `LiveAmountText`, `ProgressRing`, `MiniBars`, `OrbChart`,
  `PackedCircleIcons`, `CalendarHeatmap`, `HeroSection`, `.celebration` on the finale),
  `YearReviewScreen` (loads a year and shows it), `YearReviewLink` (the card at the top of
  Analytics, inside the window only), and Ten's message on Home ([assistant.md](assistant.md)
  §6).
- **Sharing** (`YearReviewShareCard`): DesignKit's `ShareCardFrame` in the Stories format through
  its `ShareCardSheet`, the cover's aurora as its photo, at the foot the app's icon (`LaunchIcon`)
  and "Tenra" in Inter (`brandIcon:`, `brandTypeface: .inter`, DesignKit 8.16.0 and later), so a shared
  picture says which app it is from. Without amounts by default (owner's decision, 2026-11-24: shares, the share
  of income kept, the counters); the "Amounts on the picture" switch on the last page
  (`yearReview.shareAmounts`) adds what was spent and kept and each category's amount.
- **The plan for January** on the last page, over "Share", where Ten is
  (`YearReviewView(onPlan:)`, `YearReviewView.januaryPlan`): the review closes and Ten's chat
  opens with the plan's question (`AppCoordinator.startJanuaryPlan`, [assistant.md](assistant.md)
  §6 «The plan for January»). The same from Home's message, Analytics' card and Diagnostics.
- Pinned by `YearReviewTests`; mockups of every page, the message and the picture in
  `ScreenMockupTests` while the layout is in review.

## Signal notifications

- `InsightSignalService` (`Services/Notifications/`) — diff engine: fires local pushes for NEW critical/warning signals only (7-day per-id dedup + 5/week global cap + 2-per-recompute cap; delivery inside a 09:00-21:00 window with randomized spacing (`deliveryDates`; night signals move to next morning 09:00-10:30); pending signals that stop qualifying are cancelled on the next recompute (history kept — no flapping re-push); history in UserDefaults). Pure core `selectSignals` is unit-tested (`InsightSignalServiceTests`). Wired at the END of `loadInsightsBackground` phase 2 (`.month` insights).
  - **A format change** (Settings › Dates and amounts, `AppCoordinator.formatsDidChange`) marks the current pass generation (`InsightsViewModel.rewritePendingSignalsWithNextPass`) and runs `InsightsViewModel.refreshInsightsAndWait` through a `CoalescingTask` (one pass at a time, quick changes collapse into one more; `AppCoordinator.waitUntilFormatsRefreshIdle` awaits it in tests), whether Analytics shows or not: the pass reschedules the weekly digest in the new format, and the first pass started after the change (`takesPendingSignalRewrite`, decided at its final write and passed as `processInsights(_:rewritingPending:)`) rewrites the text of the signals still pending from its insights, keeping their triggers (no new push, history and caps untouched). A pass already running when the formats changed wrote the old ones, so it never rewrites; a second change during a pass moves the rewrite to the next one. A pass cancelled by a data change while Analytics is hidden leaves the insights stale with nothing running; `refreshInsightsAndWait` then asks again (a few times at most), so the change always ends with a whole pass. Ten's kept messages are written again in the same task, each from its own values (`AssistantInbox.rewriteTexts`, [assistant.md](assistant.md) §6), then the subscription reminders and the widget.
  - **State vs event signals:** the 7-day per-id dedup suits STATES (a budget that stays overspent may remind weekly). An insight with `Insight.signalKey` is an EVENT: it pushes **once per key** (`FiredRecord(id: signalKey, isEvent: true)`, kept `eventDedupWindow` = 365 days by `retainedHistory`, persisted in the same `insightSignals.history`, so relaunches and BG refreshes respect it). Only `subscriptionPriceIncrease` sets a key (series + new amount, §Metric catalogue). Older records keyed by the plain insight id are re-keyed by `migratingLegacyEventRecords` (same date, no double count in the weekly cap). Event records still count toward the 5/week cap.
- `WeeklyDigestScheduler` — the digest at 09:00 on the first day of the week (`AppCalendar`, Settings › Dates and amounts; Settings › Notifications › Insight alerts names the day) from `.week` periodPoints, rescheduled on every recompute; body names the week it covers (stale-content guard) and gives the percent against the previous week only when written on the week's last day or later: earlier it would compare two days with seven. Toggle + per-kind toggles: `InsightSignalSettings` → `InsightSignalSettingsView` (Settings).
- **Ten writes first** (`AssistantInbox`, `Services/Agent/`): at the same call site the fresh `.month` signals (any critical/warning of a push kind, at most 2 new a day, each key once) and last week's summary (`AssistantNotices.digest`, once per week key) also become messages from Ten, independent of push permission; tomorrow's subscription charges post from `AppCoordinator.refreshAssistantInbox` (app to the front). They show on Home, never in the chat: `AssistantNoticesSection` under the accounts carries the newest unread one and how many wait; "Go through it" opens the assistant's tab with its question ([assistant.md](assistant.md) §6).
- **From Ten:** a signal and the digest carry Ten's still picture (`TenNotificationArt`, DesignKit's `ParticleCreature.image`, drawn when scheduled in the phone's appearance): surprised at a spike or a large expense (`InsightSignalKind.isSurprise`), worried at the rest, glad on the digest. Its message on Home takes the same mood (`AssistantNotice.Mood.surprised`).
- Notification ids use prefix `insightSignal_` — AppDelegate routes taps to the Analytics tab via `.insightSignalNotificationTapped`.
- **Ten's evening spending reminder** (`SpendingReminder` + pure `SpendingReminderPlan`, `Services/Notifications/`, [plan-spending-reminder.md](../archive/plans/plan-spending-reminder.md)): off until the person says yes (`SpendingReminderOfferCard` on Home's setup cards and under the turn in Ten's chat, once there is a record, both through `SpendingReminder.shouldOffer(hasRecords:offer:enabled:)`; Settings › Notifications › Spending reminder), 20:00 by default. Counted from the last reaction (Tenra to the front, `MainTabView` → `noteAppOpened`): days 0, 1, 2, 3, 5, 7 and a goodbye on 10, then silence; none on a day the person recorded something (`TransactionStore.onRecorded`, set in `AppCoordinator.init`, so background intents count; recurring occurrences and deposit interest don't, nor a CSV import, whose rows keep their own dates as `createdAt` (older expenses, not today's: the owner's decision, 2026-11-10); a new recurring series does, through `TransactionStore.onSeriesCreated` → `noteSeriesCreated`) or past the time. The series is scheduled ahead (≤ 7, one id per day, `spendingReminder_yyyy-MM-dd`) and replaced on every open, record and setting change through `CoalescingTask` (one run at a time; requests during a run collapse into one more, so a 200-row import replaces once or twice); a switch-off mid-run stops it. A record removes that day's id synchronously in `noteRecorded`, before anything can suspend a background intent. `SpendingReminderCenter` is the seam its tests fake. The first reminder after a day with entries names its latest expense category (`spendingReminder.hook`), never an amount; the hook keeps the calendar day it was recorded on (`SpendingReminderPlan.dayKey`, yyyy-MM-dd; older builds stored a start-of-day `Date`, read by `storedHook`), so a time-zone change does not move it; phrases are fixed per day (`phraseIndex`). Ten's picture drawn once per mood. A tap → `tenra://add` (cold launch: `AppCoordinator.pendingQuickAddOnLaunch`). While Tenra is open at its time it shows no banner (`AppDelegate` `willPresent`). "Remind me" with notifications already off for Tenra opens Tenra's page in iOS Settings (`acceptOffer`; not after a refusal at the prompt just shown). RevenueCat attribute `spending_reminder` (`on`/`off`/`declined`/`denied`) derived from the switch, the offer and iOS permission on every replacement and written only when it changes (`attributeValue`), via `PremiumManager.noteSpendingReminder`. A tap the coordinator missed (a background intent had built it) is taken on MainTabView's next activation (`AppCoordinator.takeLaunchQuickAdd`). The screenshot demo answers the offer (`ScreenshotDemoMode.writeSetupCardOverrides`). Pinned by `SpendingReminderPlanTests`, `SpendingReminderTests`, `SpendingReminderSchedulingTests`, `SpendingReminderWiringTests`, `CoalescingTaskTests`.
- **The first-entry reminder** (`FirstEntryNudge`, `Services/Notifications/`, since 1.13): one notification from Ten the day after install for someone who finished onboarding and recorded nothing (in 1.11-1.12 none of 37 such people came back the next day). Scheduled when the app goes to the background (`TenraApp`, after the initial load), once in the install's life (`firstEntryNudge.scheduled`), for the next day at the same hour moved into 10:00...20:00, only with a permission already given (authorized or provisional; it never asks). `TransactionStore.onRecorded` removes it (`AppCoordinator`). A tap (`AppDelegate`) opens Home, where Ten's first-entry card is, and clears the `featureTour.homeCategories` hint, so with the card hidden Home lights the category grid again. Counted as `nudge` and `open_via` `first_entry_nudge`. Pinned by `FirstEntryNudgeTests`.
- **The reminder before a Tenra Pro trial ends** (`TrialReminder`, `Services/Notifications/`; promised by the paywall): one pending request, `trialReminder`, at 10:00 two calendar days before the trial's last day (`reminderDate`), replaced on every entitlement change from `PremiumManager.apply` and removed for anything but a trial or a failed payment (`message(for:price:)`). Renewal on: the yearly (or monthly) subscription starts at the App Store's price (StoreKit `displayPrice`), "unless you cancel it", and how to cancel, words that hold if renewal is turned off in iOS Settings later; renewal off: nothing is charged, Pro closes, the records stay. A renewal the App Store could not charge (`ProStatus.billingIssue`, from RevenueCat's `billingIssueDetectedAt`; `willRenew` is false then too) says that the payment did not go through and that Pro closes, two days before the grace period ends, on a trial and on a paid period. After a purchase on the paywall `afterPurchase` asks for the full permission when Tenra has only provisional or none (`NotificationPermissionManager.shouldRequestPermission`), else the reminder would arrive silently. A tap just opens Tenra. Pinned by `TrialReminderTests`.
- Permission: both senders skip unless authorized or `.provisional`. After the full load, `ContentView` calls `NotificationPermissionManager.requestProvisionalIfUndetermined()` (quiet delivery, no system prompt) while the user is undecided and signals or the digest are on.
- `BackgroundInsightsRefresher` (`Services/Insights/`) — BGAppRefreshTask (`dakacom.Tenra.insightsRefresh`, earliest +4h, registered in AppDelegate, submitted on scenePhase → .background): headless recompute straight from `CoreDataRepository` (no TransactionStore/AppCoordinator), feeds `processInsights(.month)` + digest `reschedule(.week)`. It also rolls subscription next-charge reminders forward first (`rescheduleSubscriptionReminders`, independent of the insight toggles), so reminders keep coming when the app is not opened for a billing cycle. Does NOT run recurring/deposit catch-up — sees data as of the last foreground session. Simulator does not run BGTasks; verify on device via LLDB `_simulateLaunchForTaskWithIdentifier:`.

## Adding a New Generator — Checklist

1. Place in appropriate `+<Domain>` extension file
2. Accept all data via `DataSnapshot` parameters — no `transactionStore`
3. If filtering by date range — accept optional `txDateMap` and use it
4. If iterating series — accept `seriesMonthlyEquivalents` cache and pass to `seriesMonthlyEquivalent`
5. If adding new aggregations — piggyback on `PreAggregatedData.build()` O(N) pass
6. Return value-type Sendable struct — no class instances threaded through
7. If insight is severity-sortable, ensure `severity` field is set
8. Consider setting `cardVisual` (purpose-built feed mini-visual — see charts.md §Insight mini-visuals); pick by message type: pairwise comparison → `.barPair`, value-vs-norm → `.halfGauge`, a value per weekday (or hour) with one that matters → `.weekdayBars`, % of limit → `.ring`, composition → `.donut` (accounts) / `.proportionBar` (flat bar), per-category budget list → `.budgetBars` (top-3), progress to a discrete milestone → `.milestoneGauge`, trend with projection/extremes/custom points → `.sparkline`; a plain trend stays on the detailData sparkline fallback
9. If the result is the same for every granularity, add its id to `sharedInsightIDs` (or a prefix to `sharedInsightIDPrefixes`), and add a row to §Metric catalogue

## Granularity switching — gotchas

- **`Insight` equality MUST stay value-based** (`Models/InsightModels.swift`). Insight ids are stable across granularities (e.g. `top_spending_<category>` when the same category tops every period). With id-only `==`, SwiftUI diffing treats a new granularity's card as unchanged and skips re-render → cards show the previous period's numbers. `==` compares rendered fields; `hash` stays id-only.
- **Granularity switches must NOT cancel the in-flight recompute** (two phases, §Refresh). `currentGranularity.didSet` applies from cache if present, else sets `isLoading` and waits — starting a competing load cancels phase 2 and leaves the cache incomplete → cards lag / show the wrong granularity.
- **`healthScore` is published with the PHASE-1 write.** It needs only `.month` period data, derivable from `preAggregated` (`computePeriodDataPointsFromPreAggregated(.month)` — internal for exactly this call), so the health card appears with the rest of the feed.
- **`applyPrecomputed` never applies a missing granularity** — it keeps `isLoading=true` instead of flashing empty/stale cards.
- **Budget insights are shared, computed once per refresh.** A budget's spent covers its own period, never the granularity window, so `generateBudgetInsights` runs over ALL transactions on the first granularity and the others take the cards from `sharedInsights` (`InsightsService.budgetInsightIDs`, part of `sharedInsightIDs`). They are put back in their own feed slot, not appended with the other shared insights, so the urgent strip keeps its order. Pinned by `InsightsBudgetOnceTests`.
- **A running period is compared with the same days of the previous one**, never with all of it: the summary cards, the totals' detail screens, `mom_spending` and `income_growth` take the previous totals from `InsightsService.previousTotalsToDate` (1 to 11 November on 11 December), and name them by `comparisonToDateName` / `previousPeriodToDateLabel`. Pinned by `PreviousPeriodToDateTests`.
- **The summary card shows the CURRENT bucket.** For `.week` the current week is often empty (totals = 0) while the 52-week window total is non-zero — correct, not a bug.
- **Deep-dive subcategory breakdown reads the LINKED subcategory** (`TransactionSubcategoryLink` via store indexes), passed to `categoryDeepDivePeriods` as the `subcategoryName` lookup. The add flow leaves `tx.subcategory` nil, so grouping by `tx.subcategory` dumps everything into "no subcategory".

## Detail view & paging

- **Adding an `InsightDetailData` case → update 3 exhaustive switches**: `InsightDetailView.chartSection`, `InsightDetailView.detailSection`, and `InsightsCardView.miniChart`. Miss one → build error (or silent `EmptyView`).
- **Hero charts**: every `cardVisual` renders a DEDICATED interactive hero (`HeroSparkline`, `HeroProportionBar`, `HeroHalfGauge`, `HeroBarPair`, `HeroMilestoneGauge` — see charts.md §Hero visuals), all with `entranceDelay = 0.5` (`heroEntranceDelay`) so entrance animations start after the push (no zoom: the chart is dragged sideways, [design-system.md](../design-system.md) §4 Closing a form). Period records (`bestMonth`) have no hero (their `.sparkline` card visual draws only the feed mini): their chart is a `ChartSwitcher` in `chartSection` (`.cashFlow`, bars, every period scrolling and opening on the current one, highs and lows always on through `.chartShowsRecords()`) above the ranked lists; a hero of the whole history piled its axis labels up (the owner's check, 2026-10-30).
- **Per-`insight.type` detail variants are done by special-casing `insight.type` inside the existing `chartSection`/`detailSection` switch arms — NOT by adding an `InsightDetailData` case** (which costs the 3 exhaustive-switch updates above). E.g. `bestMonth` reuses `.periodTrend` but renders the ranked Top-10 lists; wealthGrowth reuses `.periodTrend` but lists cumulative balance. `PeriodListMetric` selects the single row value (`.cumulativeBalance`, `.expenses`, …).
- **The tone's colour (`.heroBackground`) goes behind the header only with a hero visual (`cardVisual` other than `.ring` / `.budgetBars` / `.donut` / `.weekdayBars` / nil, and not the period records' `.sparkline`), never on a screen with an `OrbChart`** (`.categoryBreakdown`, `.wealthBreakdown`) **and never behind a hero in colours of its own** (`.proportionBar`: monthly recurring, net worth; 2026-10-30): the owner's rules of 2026-10, `InsightDetailView.showsHeroColour`. A header alone on the colour ended right under it, with the full chart half on the fade.
- **Detail structure contract, top to bottom: `HeroSection` header → chart (hero visual / full chart) → cards (formula) → detail lists.** EVERY detail shows the header, including formula breakdowns — `InsightFormulaCard` is rendered with `showsHero: false` there so the metric isn't duplicated (the card keeps its icon+title row, formula rows, explainer, recommendation). The header is always **iconless** (`showsIcon: false`).
- **Detail lists live in [InsightDetailLists.swift](../../Tenra/Views/Insights/InsightDetailLists.swift)** (`InsightCategoryBreakdownList` / `InsightRecurringBreakdownList` / `InsightPeriodBreakdownList` / `InsightRankedPeriodList` / `InsightAccountBreakdownList` / `InsightDormantAccountList` / `InsightBudgetBreakdownList`), sharing one private `InsightDetailListCard` shell: `SectionHeader(.large)` 12 pt ABOVE the card, rows inside a `FormSection` (each row pads 12 pt, a divider under each row's text; a `NavigationLink` row carries `.rowDividerInset`; DesignKit 8.6.0), `.screenPadding()` owned by the shell — call sites must NOT add their own screenPadding. ⚠️ Exception: `InsightBudgetBreakdownList` does NOT use the shell — `BudgetProgressRow` (adapter over DesignKit's `LimitProgressCard`) is already a standalone card, wrapping it would nest cards. The category list is generic over the drill-down destination and is reused by the paged breakdown's pages (`periodKey:`).
- **Detail header (`InsightDetailView.headerSection`) is DesignKit's `HeroSection`.** Mapping: `title ← insight.subtitle` (insight.title is the nav title), amount slot ← metric (`FormattedAmountText` for currency metrics, `primaryText:` for percent/count + unit), centered `accessory` ← `InsightTrendBadge(.pill)`, `HeroSection.subtitle ← trend.comparisonPeriod`. Two duplication traps: (a) generators that set `trend.comparisonPeriod == subtitle` (monthOverMonth, wealthGrowth) would render the same line twice — `comparisonSubtitle` suppresses it; (b) **count-style metrics** (`"2"` + unit "categories") duplicate the count already in the subtitle — prefer an **amount** metric (total overshoot / total idle balance) and leave the count in the subtitle (budgetOverspend / projectedOverspend / accountDormancy).
- **`wealthBreakdown` chartSection renders the wealth orb from the generator's `cardVisual` `.donut` slices** (top accounts + "Other" already aggregated) via `WealthOrbSection` (private in InsightDetailView.swift): perimeter labels show ACCOUNT NAMES (`OrbChart(labelStyle: .name)`), and slice colours resolve asynchronously to the dominant logo colour (`DominantColorExtractor`) for brand-icon accounts — hash palette stays the fallback. The generator can't resolve logo colours itself (nonisolated, no image access).
- **MoM spending detail renders NO full trend chart** — `chartSection` skips `.periodTrend` for `.monthOverMonthChange`: the HeroBarPair already carries the was/now message; the period breakdown list stays.
- **`InsightFormulaCard` headerRow title is the static `insights.formula.howCalculated`** ("How it's calculated"), not `model.titleKey`, which would repeat the navigation title.
- **`InsightFormulaRow.labelText` overrides `labelKey`** — use it to put a data-driven label (date, category name) in the row heading instead of cramming `.rawText("amount — label")` into the value cell (yearOverYear rows).
- **`.categoryBreakdownPaged` renders full-screen in `InsightDetailView.body`** via `TabView(.page)`, NOT inside `detailSection` (the detailSection case is a dead `EmptyView`). A TabView must own the vertical space — nesting it in the body's `ScrollView` collapses it. The TabView is the OUTER container and **each page is its own `ScrollView { HeroSection → OrbChart (arrows overlaid) → category rows }`**, so hero and orb scroll with the list.
- **Top-spending is emitted for every finite granularity even when the current period is empty** (empty hero "no expenses", still tappable). Only `.allTime` (or a pass without period points) gets the single `.categoryBreakdown`. Paged breakdowns cover all `periodPoints` (current → first tx); `.week` is bounded by its rolling 52-week window.
- **The category drill-down (`InsightDeepDiveView`) pages the same periods**: the TabView swipe + the chevrons on its orb, through `PeriodPagerChartBand` (over DesignKit's `PagerArrows`) / `PeriodPagerEmptyState` / `PeriodPaging` ([PeriodPager.swift](../../Tenra/Views/Insights/PeriodPager.swift)), which `PagedCategoryBreakdownView` uses too — change the pager there, not per screen. Pages = `InsightsViewModel.periodDataPoints` keys at the current granularity, so it opens on the page tapped from (`periodKey`; current period for non-paged breakdowns) and steps exactly where the breakdown does. Every page (hero total + period subtitle, orb, rows, comparison) comes from ONE off-main pass, `InsightsService.categoryDeepDivePeriods` (realized only, like the breakdown, so the total equals the tapped row; previous total read even outside the window). It reloads on `InsightsViewModel.categoryDeepDiveKey` (mutationVersion + touched `transactions`, base currency, FX version, granularity + period keys, subcategory/account versions, the day) and keeps the selected period across reloads. `.allTime`: one page, no arrows, no comparison card. Stepping pinned by `PeriodPagingTests`.
- **`incomeSourceBreakdown` pages the same way** — `generateIncomeSourceBreakdown` mirrors the spending paged path off `pt.income`. It needs the **windowed** transactions, not the current bucket (`generateForecastingInsights(filteredTransactions:)` receives `windowedTransactions`); pre-narrowing to the current bucket would empty every page but the current one. `PeriodCategoryBreakdown.total` is flavor-neutral (expenses OR income), and `PagedCategoryBreakdownView` takes an `emptyTitle`, so an income page does not say "no expenses".
- **Per-generator ad-hoc tx filters MUST apply `LedgerPolicyRule.isRealized`.** `computePeriodDataPoints` and `PreAggregatedData.build` already exclude future-dated tx; a breakdown list that re-filters `expenses` by date range must too, or its rows include future tx while its % total is realized only.
- **Period-trend detail charts/lists choose metric by `insight.type`** (avg-daily → avg daily expenses, monthOverMonth → expenses, incomeGrowth → income; else cash-flow). Pass the FULL `periodPoints` (not `[prev, current]`) so the chart/list span all time. See `periodListMetric` / `periodChartSeries` in `InsightDetailView`.

## Date labels — headings vs axis

- **Hidden amounts in a subtitle.** A generator whose subtitle carries money (the savings rate's saved amount) also sets `Insight.hiddenSubtitle`, the same line with `Formatting.hiddenAmount` in place of the amount; the card and the detail header show `insight.subtitle(amountsHidden:)` with `\.amountsHidden`. The metric itself hides through `FormattedAmountText`. A new generator that puts an amount in its subtitle sets both.
- **`InsightGranularity.headingLabel(for:)`** — use for ANY date acting as a heading / row-title: breakdown-list rows, `PeriodComparisonCard`, paged pager header, wealth/spending service subtitles. Capitalized, full month names, full week range (no abbreviations). Built on `String.capitalizedFirstLetter`.
- **`InsightGranularity.periodLabel(for:)`** — axis / chart only: abbreviates `.week` ("3 янв"); month is full but locale-cased (ru → lowercase "май 2026"). Do NOT use it for headings — renders lowercase in ru locale. `PeriodDataPoint.label` is built from it (axis-oriented); heading call sites recompute via `headingLabel(for: point.key)`.

## Metric catalogue

28 generated insight types. Windows come from `InsightGranularity.dateRange(firstTransactionDate:)`:
`.week` = the last 52 weeks (rolling), `.month` / `.quarter` / `.year` / `.allTime` = first
transaction → today. Weeks start on `AppCalendar.current`'s first weekday (Settings › Dates and amounts,
the region's by default); a pass takes one calendar for its windows and period points
(`DataSnapshot.calendar`, passed to `dateRange`, the cursor's keys and each key's `periodStart`),
so a change mid-pass never mixes two week starts in them. "Bucket" = one period of the granularity (`currentPeriodKey`,
`previousPeriodKey`); `.allTime` has a single bucket. All money is realized, in base currency,
classified by `moneyBucket` unless a row says otherwise. **Shared** insights are computed on the
first granularity of a refresh and reused for the others (`sharedInsightIDs`,
`budgetInsightIDs`, prefixes `price_increase_` / `large_tx_` in `InsightsService.swift`); the
others are recomputed per granularity.

| Insight id · type | File | Formula and conditions | Window | Severity | Shared |
|---|---|---|---|---|---|
| `top_spending` · `.topSpendingCategory` | +Spending | Largest expense category of the current bucket; metric = its amount; the subtitle says its share of the bucket ("Продукты, 34% трат", `InsightsService.shareOfSpendingSubtitle`); no trend, since a share is not a change. Detail `.categoryBreakdownPaged`, one page per bucket | finite: page per bucket, opens on the current one; `.allTime`: id `top_spending_<category>`, one `.categoryBreakdown` over all history | neutral: a share is no worry by itself (one purchase of a newcomer is 100%) | no |
| `top_merchant` · `.topMerchant` | +Spending | Merchant with the most spent in the current bucket: realized `.expense` transactions grouped by `normalizedMerchant` (store numbers merge; a description that only repeats its category's name is skipped; points merged into a brand count as the brand, under its name, and a payment linked to a merchant by hand as that merchant's: `DataSnapshot.merchantBrands`, [intents.md](intents.md) §6.1); metric = its amount; the subtitle says its share of the bucket's realized expenses (loan payments included), as on `top_spending`; no trend. Needs ≥ 3 merchants. Detail `.categoryBreakdown` of the top 10, each in its most used category's colour and icon, read-only (`InsightsView` gives it no category drill-down) | bucket (`.allTime`: whole history) | neutral | no |
| `mom_spending` · `.monthOverMonthChange` | +Spending | Expenses of the current bucket vs the previous one up to the same day (`InsightGranularity.previousPeriodToDate`; the whole previous one on the current's last day); needs previous > 0 | buckets; none for `.allTime`, which has nothing before it | warning > +20%, positive < −10% | no |
| `avg_daily` · `.averageDailySpending` | +Spending | Current bucket expenses ÷ its days so far, today included (`daysForDailyAverage`; a finished bucket: all its days); trend vs the daily average of the same days of the previous bucket (`previousPeriodToDate`), so rent on the 1st weighs the same in both; none for `.allTime` | bucket (`.allTime`: whole history) | neutral | no |
| `spending_spike` · `.spendingSpike` | +Spending | The category that took far more than usual by this day of the month (`categoriesAboveUsual`): its everyday spending is ≥ 1.5× the average of the 3 previous months by the same day, and the rise ≥ 3% of what those months took by then; the largest rise in money wins. Series, loan payments and one payment larger than the rest of its category raise no alarm. The amounts shown are everything the category took, against last month by the same day. Silent until the 3 previous months were recorded from their first day | this month + 3 previous, the same days | critical > 2×, else warning | yes |
| `category_trend_<category>` · `.categoryTrend` | +Spending | Category with ≥ 3 rises in a row over neighbouring calendar months (`risingRun`): a month without the category breaks the run, the month under way joins only when it is already past the last full one, a first month recorded from its middle does not count; the longest run wins | months: `.week` 4, `.month` 6, `.quarter` 12, `.year` 24, `.allTime` 12 | warning | no |
| `check_growth` · `.averageCheckGrowth` | +Spending | The merchant whose average check grew most in money ((now − before) × visits now): realized one-off `.expense` transactions grouped by `normalizedMerchant`, the last 90 days against the 90 before, ≥ 3 visits in each, up ≥ 15 %. Subscriptions (`recurringSeriesId`) are `subscriptionPriceIncrease`'s. Card `.barPair` (before, now), detail `.formulaBreakdown` | 90 + 90 days | neutral | yes |
| `spending_by_day` · `.spendingByDay` | +Spending | "By day": everyday spending by weekday. Everyday = realized `.expense` without `recurringSeriesId`, leaving out one-offs ≥ 4× the window's average expense. A weekday's average = its total ÷ how many of it the window had; metric = the busiest weekday's average, subtitle "on Saturdays" (`insights.byDay.on.<weekday>`). Card `.weekdayBars` (`MiniBars`). Detail `.weekdayPattern`, rendered whole in `chartSection` by `SpendingByDaySection`: `CalendarHeatmap` of the days, a weekday `BarChart` with the average line that opens on the busiest and picks the categories listed under it (top 5: averages per that weekday, shares of its total), then what stands out: weekends against weekdays per day (≥ 1.2×), the third of the month (1–10, 11–20, 21–end) against the rest per day (≥ 1.25×), up to 3 categories whose share of a weekday is ≥ 1.5× their share of the whole (≥ 3 times on it, ≥ 10 % of its total; one weekday per category). Needs ≥ 20 everyday expenses and ≥ 28 days of history | the last 52 weeks, a year (from the first transaction when shorter) | neutral | yes |
| `large_tx_<txId>` · `.largeTransaction` | +Spending | Largest non-recurring (`recurringSeriesId == nil`) `.expense` of the last 30 days, ≥ 4× the average `.expense` of the last 90 days; needs ≥ 20 expenses in those 90 days | 30 / 90 days | warning ≥ 8×, else neutral | yes |
| `income_growth` · `.incomeGrowth` | +Income | Income of the current bucket vs the previous one up to the same day, as `mom_spending`; needs previous > 0 | as `mom_spending` | positive > +10%, warning < −10% | no |
| `income_source_breakdown` · `.incomeSourceBreakdown` | +Forecasting | Income by category (deposit interest is its own source) as % of each page's `pt.income`; needs ≥ 2 income categories, or 1 plus deposit interest | page per bucket; `.allTime`: one breakdown | neutral | no |
| `budget_over` · `.budgetOverspend` | +Budget | Expense categories over budget; metric = total overshoot | each budget's own period (week, month from `budgetResetDay`, or from the last day of a month that lacks it, `CategoryBudgetService.monthlyBounds`; year) via `CategoryBudgetService.budgetProgress(for:transactions:baseCurrency:rates:)` over all transactions | critical | yes |
| `budget_projected_over` · `.projectedOverspend` | +Budget | Not over yet, but the projection is over the budget (`CategoryBudgetService.projectedSpent`): spent + the period's planned (future-dated) payments + everyday pace × days left. The pace is spending ÷ days passed, today included, without the series' rows and without a payment larger than all the others together (rent by hand), only after `max(7, periodDays / 4)` days and with spending on ≥ 4 days. The period's days are the budget's own (`periodDays`), from its reset day | as above | warning | yes |
| `budget_under` · `.budgetUnderutilized` (title "budget headroom") | +Budget | The remaining budgets under 80% spent (0% included); metric = Σ(budget − spent) | as above | positive | yes |
| `total_recurring` · `.totalRecurringCost` | +Recurring | Σ monthly equivalents of active payments (`isRecurringPayment`: no income, no transfers between own accounts; daily ×30, weekly ×4.33, quarterly ÷3, yearly ÷12), scaled to the bucket | current state × `.week` 7/30, `.quarter` 3, `.year` 12, else 1 | neutral (positive when 0) | no |
| `price_increase_<seriesId>` · `.subscriptionPriceIncrease` | +Recurring | See below; up to 3 cards, largest increase first | 30 days from the first charge at the new price | warning | yes |
| `subscription_growth` · `.subscriptionGrowth` | +Recurring | Monthly total of the recurring payments running now vs those running at the lookback's start, the ones stopped since included (their end: `lastGeneratedDate`, before 1.13 the end of the period its last charge paid for); needs ≥ 2 different series between the two, shown when the change is > 5% either way | lookback months: `.week` 1, `.month` 3, `.quarter` 6, `.year` 12, `.allTime` 12 | warning > +10%, positive < −10% | no |
| `net_cashflow` · `.netCashFlow` | +CashFlow | Income − expenses of the current bucket; trend vs the same days of the previous one (`previousTotalsToDate`), none without records there | buckets (none for `.allTime`, see below) | positive > 0; below 0 neutral, warning only when it is also behind the same day by over 10% of what was spent then: before payday every month is in the red | no |
| `period_records` · `.bestMonth` | +CashFlow | Bucket with the highest net flow; the detail ranks the best 10 and the worst 10 (deficit buckets only) | all buckets (none for `.allTime`) | neutral | no |
| `projected_balance` · `.projectedBalance` | +CashFlow | Balance of non-loan accounts included in balance + (the active series' income − payments in a month, each in the base currency, `monthlyRecurring` + an ordinary month's other income − expenses, `everydayMonth`: rows without `recurringSeriesId` over the last 3 full calendar months that have records) × period factor. No card without a full month, without any income, or without a rate for one of the currencies; metric = the projected change | factor `.week` 7/30, `.quarter` 3, `.year` 12, `.month` 1 (none for `.allTime`) | positive when the change is ≥ 0, neutral when it falls but the balance covers it, critical when the balance ends below 0 | no |
| `total_wealth` · `.totalWealth` (title "Money on accounts") | +Wealth | Σ balances of non-loan accounts included in balance, each in the base currency (`InsightsService.baseBalance`); detail per account in its own currency, card donut = top 6 + other | current state; trend = the current bucket's net flow and its share of the money at the bucket's start (no percent when that was not above 0); none for `.allTime` | positive ≥ 0, critical < 0 | no |
| `net_worth` · `.netWorth` | +Wealth | `NetWorthCalculator`: money (as `total_wealth`) + assets at their share + owed to the person − remaining principal of loans in the balance − what the person owes, all in the base currency ([assets.md](assets.md)); detail `.netWorth(NetWorthDetail)`: a `ChartSwitcher` (`.wealth` series) of net worth at the end of each period (`NetWorthCalculator.history`: the money's running balance, each asset, debt and loan as it stood then; the period not over yet holds the metric), then the formula card (money always, the other parts when not zero); trend = the change from the period before; card `.proportionBar` of what the person has when ≥ 2 parts | the metric: current state; the chart: the window's periods | positive ≥ 0, critical < 0 | no (its chart follows the granularity) |
| `wealth_growth` · `.wealthGrowth` | +Wealth | Metric = current bucket net flow, change % = that flow ÷ the money at the bucket's start, shown when \|change\| > 1%; detail = cumulative balance (`cumulativeBalancePoints`) | buckets | positive if net flow > 0, else neutral (`net_cashflow` is the one that warns) | no |
| `accountDormancy` · `.accountDormancy` | +Wealth | Accounts included in balance, not deposits, balance > 0, last transaction, incoming transfers included, > 30 days ago (`lastAccountDates`); metric = total idle balance; copy frames it as idle money / missed deposit yield | 30 days | neutral | yes |
| `savings_rate` · `.savingsRate` | +Savings | (income − expenses) ÷ income of the last completed calendar month (salary often lands at month end, so a partial month would read as a deficit); needs income > 0 | last completed month, same value for every granularity | positive > 20%, warning ≥ 10%, critical < 10% | no |
| `emergency_fund` · `.emergencyFund` | +Savings | Months covered = balance (non-loan, included) ÷ average monthly expenses of the last 3 full months (`fullMonthTotals`: the month under way and a first month recorded from its middle are left out; no card without one). When the average net flow is negative the detail adds runway = balance ÷ \|net flow\| | 3 months | months covered: positive ≥ 3, warning ≥ 1, critical < 1; with a runway, the worse of the two | yes |
| `spending_forecast` · `.spendingForecast` | +Forecasting | Spent this calendar month + `everydayPace` × days left + `plannedPayments`. The pace: expenses of the last 30 days (or of the history from 7 days on) without the series' charges, loan payments and one-offs (a purchase larger than the rest of its category and > 10% of the total). The payments: what the series charge until the month's end, each on its day (a charge that came early has its period), what the loans still ask for this month (`LoanMonthStatusService`), and rows already entered ahead | this month + 30 days | warning if the forecast > income, the larger of this month's and the average of the last 3 full months'; positive if not; neutral with no income | yes |
| `year_over_year` · `.yearOverYear` | +Forecasting | This calendar month's expenses vs the same days of the same month a year ago (all of it on the last day); only if that month was recorded from its first day; shown when \|Δ\| > 3% | 2 calendar months | positive ≤ −10%, warning ≥ +15% | yes |

The three cash-flow insights need ≥ 2 buckets, so `.allTime` (one bucket) has none of them;
`mom_spending`, `income_growth` and `wealth_growth` never show there either: nothing came before it. `InsightType`
still declares `subcategoryBreakdown` and `accountActivity`; no generator emits them.

### `subscriptionPriceIncrease`

Active series whose category is not income. Only realized linked charges in the latest
charge's currency are compared. From the latest charge, the generator walks back while
neighbouring charges differ by ≤ 5% (same price level); the oldest of those is the **first
charge at the new price**. It is compared with the last charge at the old price, or with
`series.amount` when only one charge is linked. Conditions: increase > 5% and ≤ 300%, and the
gap between the two charges is 0.5–1.6× the period of `series.frequency` (otherwise the plan's
billing period changed, e.g. monthly → yearly, and nothing is shown). The card is visible for
`InsightsService.priceIncreaseVisibleDays` (30) days from the first new-price charge; later
charges at the same price do not extend it. Detail: `formulaBreakdown` (old price, new price,
%, yearly impact, in the charge currency); card `.barPair`. `signalKey =
price_increase_<seriesId>@<currency>:<new amount>`, so each increase pushes once.

**What a figure is compared with.** A bucket under way is compared with the same days of the
previous one, never with a whole one (`previousPeriodToDate`, `previousTotalsToDate`); "an ordinary
month" is an average of full months only (`fullMonthTotals`), so it does not move while a month
runs. Both rules, and each example of the December 2026 audit, are pinned by `RightFiguresTests`,
which hold on any day of the year.

**Hidden amounts.** An amount inside a sentence is covered too while amounts are hidden:
`Insight.hiddenSubtitle`, `InsightTrend.hiddenComparisonPeriod`,
`InsightFormulaModel.recommendationAmounts`, and `HealthRecommendationBuilder`'s `amountsHidden:`.
A new sentence with an amount fills its own.

**Counts.** A subtitle with a number takes its plural from `Localizable.stringsdict`
(`PluralCountStringsTests`).

### Health score

`computeHealthScore` (+HealthScore), 0–100, over the `.month` buckets of `healthWindow`: the months
that are over and were recorded from their first day, so the score does not fall every month until
payday (a newcomer without such a month with income: all of them). Income and expenses summed, `avgMonthlyIncome` = income ÷ number of months. Unavailable when
income is 0. An unavailable score (`FinancialHealthScore.isAvailable` false) is not shown in the feed
at all: its placeholder would read as "0 / 100, needs attention" after a newcomer's first expense.

| Component | Weight | Weight, no budgets | Score |
|---|:---:|:---:|---|
| Savings rate | 30% | 40% | (income − expenses) ÷ income ÷ 20% × 100, capped at 100 |
| Budget adherence | 25% | excluded | share of budgeted categories whose spend ≤ `budgetAmount`: a monthly budget over the calendar month, a weekly or yearly one over its own period ([decision](../decisions/2026-12-30-health-score-budget-periods.md)) |
| Recurring load | 20% | 26.7% | (1 − monthly recurring payments, as `total_recurring`, ÷ avg monthly income) × 100, floor 0 |
| Emergency fund | 15% | 20% | months covered (as `emergency_fund`) ÷ 3 × 100, capped at 100 |
| Cash flow | 10% | 13.3% | the last full month's net flow ÷ avg monthly income: +20% or more = 100, 0 = 50, −20% or less = 0 |

The trend on the hero compares it with `computePreviousHealthScore`: the score as it stood at the end
of last month, over the months full by then.

### Refresh

`InsightsViewModel.loadInsightsBackground()` runs one `Task.detached`:

1. Builds `PreAggregatedData` once for all granularities.
2. **Phase 1**: `computeGranularities([currentGranularity])` plus the health score (from `.month`
   points of `preAggregated`); the shared insights come out of this pass. One MainActor write
   publishes both.
3. **Phase 2**: the other four granularities, reusing the shared insights; a second MainActor
   write. Then `InsightSignalService.processInsights` (`.month` insights) and
   `WeeklyDigestScheduler.reschedule` (`.week` points).

Both writes are generation-guarded (`computeGeneration`) and MERGE into the precomputed caches;
the final apply uses the live `currentGranularity`, so a switch during the load shows the
right tab.
