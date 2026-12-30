# Tenra — Project Guide for Claude

## Cloud session

The usual place of work is a cloud container (Linux): no Xcode, no `swiftc`, no Simulator, so Swift is never compiled here. Details and the CI jobs: [docs/testing.md](docs/testing.md).

| Changed | Check here, once, before pushing | Only CI or a workflow can |
|---|---|---|
| Swift in `Tenra/**` | `scripts/designkit_lint.sh` | `ci.yml` on the push to `claude/**`: build and TenraTests, about 40 minutes; screens: **Mockups** on the branch |
| Strings (`*.lproj`) | the key parity loop in docs/testing.md | plurals and formats: TenraTests |
| `docs/**`, this file | `python3 -I <Warehouse>/standard/lint.py --root .` | |
| The site (`docs/public/`, `scripts/build_site.py`) | `python3 scripts/build_site.py --check`, `node scripts/test_site_calc.js` | publishing (`static.yml`, from `main`) |
| Threads (`social/`, `scripts/threads*.py`) | `python3 scripts/threads.py check`, `python3 -I scripts/test_threads.py`, `python3 -I scripts/test_threads_video.py` | |
| `appstore/*.py` | `python3 -I appstore/test_asc.py`, `python3 -I appstore/test_seal.py`, `python3 -I appstore/test_ads.py` | anything that needs a key: `asc.yml`, `ads.yml`, `revenuecat.yml` |
| `server/assistant/**` | `python3 -I server/assistant/scripts/test_app_stats.py` | types, unit tests, eval and deploy: `assistant.yml` |

After a push read the run's log, do not guess. Say in the report that a Swift change was not run on a device. A session on the owner's Mac (local `xcodebuild`, Simulators, the phone, profiling) reads [docs/testing.md](docs/testing.md) «On a Mac» first.

## Project Overview

Tenra is a native iOS finance management application built with SwiftUI and CoreData. Tracks accounts, transactions, budgets, deposits, loans, recurring payments, savings goals, personal debts and assets.

**Tech Stack:**
- SwiftUI (iOS 26+ with Liquid Glass adoption)
- Swift 5.0 (project setting), targeting Swift 6 patterns; `SWIFT_STRICT_CONCURRENCY = minimal`; `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`
- CoreData for persistence (v19 schema)
- Observation framework (@Observable)
- MVVM + Coordinator architecture

## Architecture at a Glance

- **AppCoordinator**: the DI container, two-phase startup (accounts and categories first, the full load after).
- **TransactionStore**: the single source of truth for transactions, accounts and categories, all ~19k transactions in memory.
- **BalanceCoordinator**: the single entry point for balances.
- **Repositories**: accounts, transactions, categories and series go through `DataRepositoryProtocol` over `Services/Repository/`; goals, debts, assets and Ten's threads and facts have stores of their own outside it. A new method of the protocol goes into three places: the repository, `UserDefaultsRepository` (previews) and the test mock.
- `Account`, `Transaction`, `DepositInfo` and `LoanInfo` all live in `Tenra/Models/Transaction.swift`; there is no `Models/Account.swift`.
- The Xcode project uses file-system-synchronized groups: adding, deleting or renaming a file needs no `project.pbxproj` edit.

Folders, where a new file goes, names: [docs/architecture.md](docs/architecture.md) «Where a file goes».

## When to Read Which Doc

| Working on... | Read first |
|---|---|
| AppCoordinator, TransactionStore role, BalanceCoordinator, Repository pattern, CoreData v19 model, backups; where a new file goes and how it is named | [docs/architecture.md](docs/architecture.md) |
| `@Observable`, `Task`, `MainActor`, `nonisolated`, CoreData threading, `Sendable`; a view that caches store data in `@State`, a detail screen's refresh trigger | [docs/concurrency.md](docs/concurrency.md) |
| `Views/Components/**`, a new screen or sheet, DesignKit in Tenra (bridge, adapters, screen patterns), amount formatting, the formats of Settings › Dates and amounts (`FormatSettings`, `NumberDisplay`, `AppCalendar`), dates and category styling, animations and effects | [docs/design-system.md](docs/design-system.md); tokens and components themselves: DesignKit's `docs/design-system.md` |
| `Services/Insights/**` (operational guide) | [docs/domains/insights.md](docs/domains/insights.md) |
| `Services/Notifications/**` (insight signals, weekly digest, subscription reminders) | [docs/domains/insights.md](docs/domains/insights.md) §Signal notifications |
| Per-metric formulas, granularity, severity behavior | [docs/domains/insights.md](docs/domains/insights.md) §Metric catalogue |
| Building, running or writing tests, iOS 27 APIs, a session on a Mac, profiling | [docs/testing.md](docs/testing.md) |
| Localization, adding/editing UI strings, `*.lproj`, `.stringsdict`, adding a language | [docs/localization.md](docs/localization.md) |
| The order of growth work, the site's landing pages and calculators (`scripts/build_site.py`, `docs/public/`) | [docs/plan-growth.md](docs/plan-growth.md) |
| Sales and retention: first-run, habit and trial mechanisms | [docs/plan-sales.md](docs/plan-sales.md) |
| The app's usage counts: `Services/Analytics/**` (`UsageEvents`, `ProductAnalytics` / PostHog), `/v1/events`, `app-stats`, the statistics switch | [docs/domains/analytics.md](docs/domains/analytics.md) |
| The product, Tenra Pro prices, release prep, ASC versions/metadata, ASO, downloads/MRR analytics, ratings, ads | [docs/promotion-plan.md](docs/promotion-plan.md) — living doc, UPDATE it in the same session (releases §1, metrics §6, open tasks §7) |
| TestFlight builds from the cloud, reading App Store Connect (`appstore/asc.py`, `testflight.yml`, `asc.yml`), Apple Ads reports and keywords (`appstore/ads.py`, `ads.yml`) | [docs/asc.md](docs/asc.md) |
| The Tenra account on Threads: replies to people asking for an expense tracker, posts (`social/threads.json`, `scripts/threads.py`, `threads.yml`), Ten's voice in public | [docs/threads.md](docs/threads.md) |
| TransactionStore CRUD, FRC, addBatch, NSBatchDeleteRequest | [docs/domains/transactions.md](docs/domains/transactions.md) |
| Categories, subcategories, budgets, category/subcategory indexes, style cache, reorder | [docs/domains/categories.md](docs/domains/categories.md) |
| Accounts indexes (accountAggregatesByAccountId, transactionsBySeriesId, parsedDateByDateString), AccountDetailView, ranking | [docs/domains/accounts.md](docs/domains/accounts.md) |
| Deposits, DepositInfo, interest accrual, capitalization | [docs/domains/deposits.md](docs/domains/deposits.md) |
| Loans, LoanInfo, LoanPaymentService, manual payments, linking | [docs/domains/loans.md](docs/domains/loans.md) |
| Savings goals, personal debts (`GoalStore`, `DebtStore`, `Views/Goals`, `Views/Debts`, `MoneyEntrySheet`) | [docs/domains/goals-and-debts.md](docs/domains/goals-and-debts.md) |
| Assets (`AssetStore`, `Services/Assets`, `Views/Assets`, `AssetEntity`), valuations, gain and growth, rent and upkeep, the sale, net worth (`NetWorthCalculator`) | [docs/domains/assets.md](docs/domains/assets.md) |
| Tenra Pro in the code: `Services/Premium/**`, `Views/Premium/**`, a gate, the paywall sheet, offer codes, Founding Users | [docs/domains/premium.md](docs/domains/premium.md) |
| Recurring transactions, RecurringStore, series + occurrences | [docs/domains/recurring.md](docs/domains/recurring.md) |
| Swift Charts (insight charts = DesignKit trend charts + `PeriodChartAdapters.swift`, scrollable, sparklines) | [docs/domains/charts.md](docs/domains/charts.md) |
| CSV import/export round-trip rules | [docs/domains/csv.md](docs/domains/csv.md) |
| `Services/Import/**`, statement/receipt recognition, Vision documents, Apple Intelligence parsing | [docs/domains/import.md](docs/domains/import.md) |
| VoiceInput, speech recognition, the voice level, EdgeGlow and the orb | [docs/domains/voice.md](docs/domains/voice.md) |
| FX rates, currency conversion, prewarm, providers, base-currency aggregation (`convertSync` vs `convertedAmount`) | [docs/domains/currency.md](docs/domains/currency.md) |
| Logo providers, ServiceLogoRegistry, jsDelivr | [docs/domains/logos.md](docs/domains/logos.md) |
| Performance hot-paths, SwiftUI Layout gotchas, `#Preview` crashes, common cross-domain pitfalls, ignorable Simulator console warnings | [docs/gotchas.md](docs/gotchas.md) |
| `Tenra/Intents/**`, `Services/Intents/**`, Siri, App Shortcuts, the Wallet automation | [docs/domains/intents.md](docs/domains/intents.md) |
| Adding a CoreData entity/attribute, bumping `Tenra.xcdatamodeld` | `/coredata-schema-bump` skill |
| Open items and ideas; decisions that stand | `docs/backlog/` (a file per task), `docs/decisions/` (a file per decision); formats in the standard block below. The project's passport: [docs/project.md](docs/project.md) |
| The AI assistant (Ten): `Services/Agent/**`, `Views/Assistant/**`, `server/assistant/**` (Cloudflare Worker, prompt, tools, eval), the app ↔ server protocol, the mascot, reply blocks | [docs/domains/assistant.md](docs/domains/assistant.md) (§8 protocol, §12 setup); Apple models and Siri on iOS 27: [docs/plan-assistant-ios27.md](docs/plan-assistant-ios27.md); Ten as an agent for the app: [docs/plans/2026-12-10-ten-full-agent.md](docs/plans/2026-12-10-ten-full-agent.md); Ten's looks, wardrobe, quests and moments: [docs/plan-ten-gamification.md](docs/plan-ten-gamification.md) |

**Rule**: before editing files in a domain, Read the matching doc.

## Critical Red Flags

These cause silent data corruption or crashes — internalize even without reading the domain doc:

1. ⚠️ **`TransactionsViewModel.allTransactions` setter is a no-op.** To delete transactions, use `TransactionStore.deleteTransactions(forAccountId:/forAccountIds:/forCategoryName:type:)` (one `.bulkDeleted` through `deleteTransactionsInBulk`) or `delete(_:)` for one. See [domains/transactions.md](docs/domains/transactions.md).
2. ⚠️ **Deposit interest state is advanced only by `DepositInterestService.reconcileDepositInterest`.** `DepositInfo.interestAccruedForCurrentPeriod`, `lastInterestCalculationDate` and `lastInterestPostingMonth` are initialised when a deposit is created or converted (`DepositInfo.init`, `DepositEditView`) and reset by `DepositsViewModel.recalculateInterest`, which then runs the reconciler again; nothing else writes them. There is no stored principal: the balance is `initialBalance` plus contributions (`BalanceCalculationEngine`), and capitalization grows only the reconciler's running principal. Linking transactions as interest rewrites their type, category and account, never `DepositInfo`. See [domains/deposits.md](docs/domains/deposits.md).
3. ⚠️ **NEVER use `NSBatchDeleteRequest` then `context.save()` on the SAME context** when deleted objects have inverse relationships. Use `context.delete()` instead. See [domains/transactions.md](docs/domains/transactions.md#coredata-gotchas).
4. ⚠️ **SwiftUI `List` with 500+ Sections = hard freeze.** Always slice via `Array(sections.prefix(visibleSectionLimit))` with infinite-scroll trigger. See [gotchas.md](docs/gotchas.md).
5. ⚠️ **Generated recurring tx subcategories require explicit linking.** Always `await transactionStore.createSeries(series)` then call `categoriesViewModel.linkSubcategoriesToTransaction(...)`. See [domains/recurring.md](docs/domains/recurring.md).
6. ⚠️ **`Transaction.convertedAmount` is in *account* currency, NOT base currency.** Never sum `convertedAmount ?? amount` across multi-currency transactions to get a base-currency total — bug shows as `$20 + $100 = "120 KZT"`. Always convert via `CurrencyConverter.convertSync(amount: tx.amount, from: tx.currency, to: baseCurrency)` with `convertedAmount ?? amount` as a cold-cache fallback only. See [domains/currency.md](docs/domains/currency.md).
7. ⚠️ **NEVER render a money amount without a canonical formatter.** Forbidden in UI code: `Text("\(amount) \(currency)")`, `Text(String(format: "%.2f", amount))`, ad-hoc `NumberFormatter()` inside `body`/`List`/`ForEach`, raw `Formatting.formatCurrency(...)` for display (it always shows `.00`). Required: `FormattedAmountText` for standalone views, `UniversalRow(label, config: .info, accessory: .amount(amount, currency:))` / `InfoRowConfig(... amount: currency:)` for info rows, `Formatting.formatCurrencySmart(_:currency:)` only when a `String` is needed (composed strings, hero subtitles). Overflow is the component's job, not the call site's: `FormattedAmountText` abbreviates via `AmountDisplayPolicy` (`.adaptive` by default) only when the full number doesn't fit — never pre-shorten with `Formatting.formatCurrencyCompact`. See [design-system.md §5 Amounts](docs/design-system.md#5-amounts).
8. ⚠️ **All balance / account-&-category aggregate / budget money math derives from one rule: `BalanceCalculationEngine.contribution(of:to:policy:)` + `LedgerPolicyRule.isRealized`.** Realized figures exclude future-dated tx (`txDate <= today`); forecasts include them. Don't re-implement per-type sign tables. Loan account balance derives from `loanInfo.remainingPrincipal` (never sum loan legs into balance); `DepositInterestService.principalDelta` is intentionally separate (capitalization gate) — don't merge it. Evidence + the phased refactor that established this model is archived at [docs/archive/data-integrity-audit-2026-05-25.md](docs/archive/data-integrity-audit-2026-05-25.md).
9. ⚠️ **Heavy `loadData()`-style post-processing (per-tx Sets, Dictionaries, per-account/category/series grouping, DateFormatter sweeps, cold-rebuild aggregates) MUST go off MainActor via `Task.detached` + a `Sendable` snapshot struct.** Precedents: [`InsightsService.DataSnapshot`](Tenra/Services/Insights/InsightsService.swift), [`TransactionStore+LoadSnapshot.swift`](Tenra/ViewModels/TransactionStore+LoadSnapshot.swift) (load), [`SummaryCalculator`](Tenra/Services/Transactions/SummaryCalculator.swift) (per-filter). Direct on-MainActor sweeps over 19k tx stall the home-screen reveal animation. See [docs/concurrency.md](docs/concurrency.md) §DataSnapshot.
10. ⚠️ **Editing a linked transaction must NEVER mutate its parent `RecurringSeries`.** `RecurringSeries.amount/currency/category/description/frequency/isActive` are canonical — series edits go through [SubscriptionEditView](Tenra/Views/Subscriptions/SubscriptionEditView.swift) (with its propagation prompt). `TransactionEditCoordinator.handleRecurringSeries` only creates a series when converting a one-off tx into a recurring one; it must NOT write to an existing series. Past symptom: editing today's subscription tx silently rewrote the subscription's hero amount and resumed paused series.
11. ⚠️ **All income/expense/transfer summary totals derive from one rule: `TransactionType.summaryContribution(isFuture:)`** ([Models/SummaryContribution.swift](Tenra/Models/SummaryContribution.swift)). `SummaryCalculator`, `TransactionQueryService` and `InsightsService.moneyBucket` all route through it. NEVER add an ad-hoc `switch tx.type` for a summary card — that's how three summary paths silently diverged (deposit interest counted as income on home, dropped on history). Pinned by `SummaryContributionTests`. A total over all accounts also goes through [`CountedMoney`](Tenra/Services/Transactions/CountedMoney.swift): accounts outside the total balance do not count ([domains/insights.md](docs/domains/insights.md)).
12. ⚠️ **Every memoization key / SwiftUI refresh trigger / cache-invalidation must include EVERY dimension the cached value depends on.** This is the single recurring stale-data defect: a key that omits a dimension which can change without changing the others returns a stale hit until app restart (fresh process = empty cache). Standard dimensions for any money/category/account cache: `transactionStore.mutationVersion` (NOT `transactionsCount` — misses in-place edits), `baseCurrency`, `currencyRatesVersion` (FX refresh), `categoriesMutationVersion`, `accountsMutationVersion` (or observe the `accounts` array), the active `TimeFilter`, category icon/colour/budget, and **today's date** for realized-vs-forecast or period-relative values. When wiring a cache into one trigger (e.g. aggregates into the FX observer), wire EVERY cache that shares that dimension. Prefer the existing O(1) `TransactionStore` indexes over a new snapshot cache. Evidence for this rule — 19 concrete instances + per-finding fixes — is archived at [docs/archive/cache-audit-2026-06-03.md](docs/archive/cache-audit-2026-06-03.md); the rule above is self-contained.
13. ⚠️ **App is localized into 12 locales** (en, ru, de, es, fr, tr, pt-BR, it, uk, ja, ko, kk — `Tenra/*.lproj/Localizable.strings`; the widget extension has its own `TenraWidgets/*.lproj`). Adding/editing a UI string means updating EVERY locale, else the 11 non-English locales render the raw key. Verify parity: `diff <(grep -oE '^"[^"]+"' Tenra/en.lproj/Localizable.strings) <(grep -oE '^"[^"]+"' Tenra/<L>.lproj/Localizable.strings)`. New locale = register in BOTH `knownRegions` (project.pbxproj) AND `CFBundleLocalizations` (Info.plist). Plurals live in `.stringsdict` (ru/uk: one/few/many/other; ja/ko: other only; kk and the rest: one/other). Adding keys via shell: do NOT use `perl -CSD` (re-encodes the script's UTF-8 bytes → mojibake in non-ASCII locales); use `python3` with `io.open(encoding="utf-8")`, then grep-verify one non-ASCII locale (ru/ja). See [docs/localization.md](docs/localization.md).
14. ⚠️ **Format-specifier order in `Localizable.strings`.** When a translation reorders `%@`/`%lld`/`%d` vs the English key, it MUST use positional specifiers (`%1$@ … %3$lld … %2$@`) — reordering plain specifiers binds args by appearance order and mismatches type (`%lld` lands on a String → garbage/crash). NEVER mix positional and plain in one string. Also: a bare `%` in a string rendered via `String(localized:)` (no `String(format:)`) must stay single — do NOT double it to `%%` (only format-strings with args need `%%`). Audit specifier parity before build; it caused real bugs in de, ko and ja.
15. ⚠️ **NEVER call `DateFormatter.date(from:)` in a loop over transactions — use [`FastDateParser`](Tenra/Utils/FastDateParser.swift).** Measured ~13.4 µs/call = 254 ms per 19k pass vs 4.8 ms (~53×); it was the single dominant CPU cost in the app. Applies to the canonical `"yyyy-MM-dd"` storage format only — user-facing localized dates stay on `DateFormatters`. Equivalence (including DateFormatter's *non-uniform* strictness: month 13 → nil, but 30 Feb → 2 Mar) is pinned by `FastDateParserTests`. Any `DateFormatter` parsing a stored key MUST set `locale = en_US_POSIX`, else non-Gregorian device regions misparse. In bulk conversion loops use `RateSnapshot` rather than `CurrencyConverter.convertSync`. See [docs/gotchas.md](docs/gotchas.md) §Date parsing.
16. ⚠️ **`VoiceInputParser.categoryMap` is a flat `[String: ...]` literal — a duplicate key CRASHES at runtime (compiles fine).** When adding per-language category keywords, a key already used by another language (e.g. `benzin` DE+TR, `médico` ES+IT, `бензин` RU+UK) traps on first access. Grep the block for dup keys before building; omit collisions (a shared concept with an identically-spelled target already resolves). Same applies to `CSVColumnMapping.typeMappings`.

## Common Tasks

### Adding a New Feature
1. Create model (if needed) in `Models/`
2. Add service logic in `Services/` or enhance existing Store
3. Create/update ViewModel in `ViewModels/`
4. Build SwiftUI view in `Views/`
5. Wire up dependencies in `AppCoordinator`
6. Tell Ten: a paragraph in the guide to Tenra (`server/assistant/src/prompt.ts`, [domains/assistant.md](docs/domains/assistant.md) §1), once the feature is in the store

### Working with Transactions
- Use `TransactionStore` for all transaction operations
- Mutations go through `TransactionEvent` (`Models/TransactionEvent.swift`) and `TransactionStore.apply`
- Read [domains/transactions.md](docs/domains/transactions.md) before mutating CRUD/FRC/batch paths

### Working with Balance
- `BalanceCoordinator` only. A public method that changes a balance MUST update `self.balances` AND call `persistBalance()`.
- After a mutation on a known small set of accounts: `transactionsViewModel.recalculateBalances(for:)`, never `recalculateAccountBalances()` (rescans all transactions on MainActor).
- ⚠️ `initialBalance` changes after creation only through `BalanceCoordinator.persistInitialBalance`; the in-memory `setInitialBalance` is lost on relaunch and the balance comes back wrong. Why: [docs/architecture.md](docs/architecture.md) «BalanceCoordinator».

### UI Components
- Tokens and shared components live in the **DesignKit** package (shared with Dalada and Platina). **Every component goes to DesignKit**, by a DesignKit PR, even if only Tenra uses it (owner's decision, 2026-10); never a copy here. `Views/Components/` keeps parts of screens and adapters over Tenra's models.
- **No raw design values**, no per-feature icon wrappers, no hand-rolled card or row shells; rows of a section pad themselves. CI `design-lint` checks it, `scripts/designkit_lint.sh` here.
- Rules, adapters, screen patterns and amounts: [docs/design-system.md](docs/design-system.md).

### Entity detail view refresh trigger
A detail screen that caches transactions in `@State` keys its `.task(id:)` on `transactionStore.mutationVersion` (never on a count) and also reads `transactionStore.transactions.count`, since `mutationVersion` is `@ObservationIgnored`. An empty state is gated on the store, never on the snapshot. Both patterns: [docs/concurrency.md](docs/concurrency.md) «@Observable Rules».

### No swipe actions
The app has none (DesignKit 8.0.0's one set of actions, and the design lint fails on `.swipeActions`): a tap opens or edits, a long press (`.contextMenu`) shows the rest, as on [`TransactionCard`](Tenra/Views/Components/Cards/TransactionCard.swift). A new action on a row goes into its context menu.

## Monetization (Tenra Pro)

- **SDK isolation**: only `ProductAnalytics` imports `PostHog`, only `PremiumManager` imports `RevenueCat`, only `PaywallSheet` imports `RevenueCatUI`. A gate depends on `premium.isPro` alone.
- **Never gated**: Insights, CSV export (the user's data is always exportable), savings goals, Apple Pay auto-capture and merchants, bank notification capture, the year in review.
- **Every section is open, Pro lifts how many** (since 1.13, [decision](docs/decisions/2026-12-29-free-limits.md)): records without a limit; 3 accounts, 1 deposit, 1 loan, 3 open debts, 1 asset, 10 voice records and 10 answers of Ten a month, 1 import. A limit is about adding: what is kept above it stays open. The numbers live in `PremiumConfig`. In the store (1.12) deposits, loans, debts and assets are still Pro.
- `isFounder` (free forever) is never revoked: only `markFounder` writes it, only `true`.
- **Prices are read, never remembered**: read them from App Store Connect before stating or changing one; a change is a dry run shown to the owner, then `--apply` ([docs/promotion-plan.md](docs/promotion-plan.md) §2 «Цены по витринам»).
- What is gated, placements, the paywall, offer codes, testing purchases: [docs/domains/premium.md](docs/domains/premium.md).

## CoreData Schema Bumps

The checklist (currently v19) is the `/coredata-schema-bump` skill ([.claude/skills/coredata-schema-bump/SKILL.md](.claude/skills/coredata-schema-bump/SKILL.md)): invoke it before touching `Tenra.xcdatamodeld`.

## Testing

- A test is never skipped, disabled or wrapped in `#if false` to make a run green: when the API has drifted, bring the test up to date in the same change.
- ⚠️ NEVER pass `-ScreenshotDemo` on the owner's phone: it overwrites UserDefaults and seeds the real CoreData store (`TEST_RUNNER_NO_DEMO=1` exists for this).
- A green Simulator run does not clear a touch or layout bug: that is checked on a device.
- Testing effort follows the standard's SES-6 to SES-8 (the block below), with one exception: a full run that fails with no failing test is re-run once.
- Before writing a test read [docs/testing.md](docs/testing.md) «Rules for tests»: shared state (`.sharedProcessState`, `CurrencyRateStore`), `@MainActor` suites, waits that count polls, a retained `TransactionStore`, `-only-testing` by suite.

## Working rules

- Read the code and the matching doc before editing; follow the existing patterns, no abstractions or features nobody asked for. Observation, not Combine. Unsure about a business requirement: ask the owner.
- Commits: short, descriptive, conventional where it fits, with the co-author line.
- After merging changes the user can see, start the TestFlight build ([docs/asc.md](docs/asc.md)): it does not start by itself.
- A growth task (release prep, ASO or metadata, App Store Connect or RevenueCat analytics) also updates [docs/promotion-plan.md](docs/promotion-plan.md) (§1, §6, §7), the single source of truth for growth.
- An iOS 27 API goes inside `#if compiler(>=6.4)` with `if #available(iOS 27, *)` and the iOS 26 path in `#else` ([docs/testing.md](docs/testing.md) «iOS 27 APIs»).

### Don't
- **Don't build custom search UI, system search only** ([docs/design-system.md](docs/design-system.md) §4 Search). User rule.
- **Don't use em dashes (—) in any user-facing text**: UI strings (`Localizable.strings`), ASC metadata (description/promo/What's New), release notes, screenshot captions, push/notification copy. Reads as AI-generated. Rephrase with a comma, colon, period, or split the sentence. (Legitimate uses stay: minus signs for amounts, list bullets in code/docs.)
- Don't treat a green build as "previews work": a new `@Environment(T.self)` in a view means updating every `#Preview` in that file, else the preview crashes ([docs/gotchas.md](docs/gotchas.md)).
- To check a layout you changed, or to show the owner one before it ships: the **Mockups** workflow on your branch, once, when the change is ready ([docs/testing.md](docs/testing.md), [docs/asc.md](docs/asc.md) «Макеты экранов»).
- **Don't change the layout of shipped UI components as a side effect of an audit or plan** (category grid: 3 per row, one-line titles). Report and ask first. User rule.
- ⚠️ Bank statements the user shares contain name/IIN/IBAN/balances/counterparties: never commit the files or any value from them (tests, comments, docs, commit messages). Invent fixtures; grep the diff for real values before committing.
- ⚠️ **The repository is public, its whole history and its Actions logs too** (owner's decision, [docs/decisions/2026-11-10-repositories-public.md](docs/decisions/2026-11-10-repositories-public.md)): a key that lands in a commit stays readable after it is deleted, so it must be revoked, not just removed. Secrets live only in GitHub repository secrets (and the cloud environment's network secrets); the code carries only keys made to ship inside the app (RevenueCat `appl_…`, Logo.dev `pk_…`). Scan a change before pushing: `gitleaks git . --log-opts="origin/main..HEAD" --redact` (`brew install gitleaks`; in a cloud session `go install github.com/zricethezav/gitleaks/v8@v8.28.0`). Evidence: the 2026-11-10 audit of every public repository, archived at [docs/archive/security-audit-2026-11-10.md](docs/archive/security-audit-2026-11-10.md).

## Documentation

- **Every change updates the docs it makes stale, in the same commit**: the domain doc, the plan in flight, the backlog task, `docs/release-notes.md` for what the user sees, and this file when a rule or a command changes. A task is not done while a doc it touches is stale.
- **A plan is re-checked against the code** when a session picks it up, before release prep and in the Saturday session. A stale plan is a bug.
- Current documentation is in `docs/`, what is no longer current moves to `docs/archive/`. This file stays thin: what fits a domain doc goes there, with a row in the table above.
- What to update when, where things live, names, skills with folders of their own: [docs/README.md](docs/README.md) «Rules».

---

<!-- designkit:agents:start -->
<!-- From DesignKit 9.34.0, docs/agents.md. Do not edit here: the DesignKit update workflow rewrites it. -->

## DesignKit for an app's agent

The short version of DesignKit's rules for a session working in Tenra, Dalada or Platina (8.9.0, benchmark
round 4: Astryx's `init`, which writes such a block into an app's AGENTS.md). Each app's
**DesignKit update** workflow puts this file into the app's CLAUDE.md between the
`designkit:agents` markers when it moves the pin (`scripts/sync_agents_block.py`), so it always
matches the version the app builds with (Tenra, Dalada and, since 2026-11-25, Platina); an app
that moves its pin by hand runs the script with the bump. Do not edit the block in the app; change it here.

### Look a component up

- `docs/components.md` in the DesignKit checkout: one entry per component (`### Name`), what it is
  for, its initialisers, rules, do and don't, its skeleton. `docs/components.json` is the same as
  data. The full rules: `docs/design-system.md`.
- The Gallery app (TestFlight) shows every component with its parameters and states.
- A missing component goes to DesignKit by PR (CLAUDE.md, "Porting a component"), or by an issue
  from the "Component request" template; the app keeps a thin adapter over its model.

### The rules

1. Tokens, never raw values: `AppColors`, `AppTypography`, `AppSpacing`, `AppRadius`,
   `AppIconSize`, `AppLayout`, `AppAnimation` / `AppMotion`. Colours by role, one name each
   (docs/design-system.md, "Which colour where"): `AppColors.Text.*`, `.Background.*`,
   `.Status.*`, `.Border.*`, `.Data`, and the flat `accent` / `accentFill` only. Text in
   the accent is `AppColors.Text.action`; status text `AppColors.Status.*Text` (4.5:1); a colour
   of your own as text is `AppColors.readable(color)` on `AppColors.pale(color)`; a shape inside
   a card is `AppColors.Background.container` / `.containerStrong`; a ring or a disc that cuts a
   shape out (round an avatar, a chart's point) is `.surfaceBackground`, never the page's colour.
   Money colours (income, a transfer) are the app's own, passed to the components.
2. Every symbol is an `Icon`: a glyph under 44 pt, a tile on its plate from 44 pt. iOS's own bars,
   menus, tabs and segments, and a symbol inside a line of text, stay `Image` / `Label`. A symbol
   is named as Apple names it and drawn through DesignKit, so `DesignKitTheme.symbols` (Phosphor's
   icons by default, or Apple's) reaches it: `Image(symbol:)`, `UIImage.symbol(_:)`, `symbol:` on
   `Label`, `Button`, `Menu`, `Toggle`, `Tab`; never `systemName:` / `systemImage:`. Siri and App
   Shortcuts (`systemImageName:`) keep Apple's. Every target that shows symbols (the app, each
   extension) links the `DesignKitPhosphor` product, or its symbols stay Apple's.
3. A form or settings list is `FormSection` cards of `UniversalRow(_:icon:accessory:)`; the
   section draws the dividers. No system `Form`. The cards are Liquid Glass, or a grey fill when
   the app sets `DesignKitTheme.surface = .fill` (8.12.0); no glass or grey of your own.
   Dark enough to read, the secondary grey is `DesignKitTheme.secondaryText = .readable` (9.23.0),
   set beside it: 4.5:1 in light mode, where the system's is 3.4:1.
4. A list of things a person keeps is a `CardList`: a tap opens, a long press shows Edit and
   Delete, the toolbar selects, reorders and adds. No swipe actions.
5. Every view that shows data has a skeleton (`<Name>Skeleton`); a list that loads pages ends in
   `LoadMoreFooter`; pull to refresh is `.dsRefreshable { … }` on the list itself, never the
   system's `.refreshable`.
6. An outcome that comes and goes is spoken: `MessageBanner` and the failure states of
   DesignKit's components do it; an app's own outcome calls `AccessibilityAnnouncer.announce(_:)`.
7. Motion through DesignKit (`AppMotion` springs, `.popIn`, `.riseIn`, effects); what leaves goes
   quicker on `AppAnimation.exit` (`.transition(.quickExit(.riseIn))`), a tooltip or a menu at once; everything stops
   under Reduce Motion and `.designKitMotion(false)`.
8. On an iPad or a Mac a scrolling screen keeps to a column: `.readableWidth()` after
   `.screenPadding()` (8.13.0); a detail screen puts its summaries beside the main column in
   `AdaptiveColumns`, the phone's layout in `narrow:` (8.15.0). No checks for the device or the
   screen size: the width the view gets decides.
9. No form closes by a missed swipe (9.29.0): it knows whether the person changed anything
   (`FormBaseline`) and passes it to `EditSheetContainer(hasChanges:)` or
   `.holdsUnsavedChanges(_:)` (9.32.0); its ✕ and Back close at once, with no question. A pushed
   screen with something dragged sideways (a slider, a carousel, a chart) has
   `.backSwipeFromEdge()`. A form never opens by a zoom, and every sheet has its ✕.
10. DesignKit ships no translations: the app adds the strings of DesignKit's own keys. A component
   you start using, or a new DesignKit version, can bring keys: add each to the app's string
   catalogue in every language the app ships (`docs/localization-keys.md` in the DesignKit
   checkout: the key, where it is seen, its English). A missing one builds without a word and
   shows English, or the raw key (`button.save`), on the screen; `designkit_strings.py` below
   finds it.

### What a screen needs → the component

| Need | Component |
|---|---|
| A button | `DSButton` (`.dsButton` for a custom label) |
| A form, settings | `FormSection` + `UniversalRow(accessory: .toggle / .menu / .picker / .date / .stepper / .slider / .navigation / .action / .info)` |
| A list of the person's things | `CardList` (a card per item, or rows in one card), `ItemRow` + `MetaLine` |
| Pick from a long list, with search and "Create" | `SearchablePicker` |
| Pick from a few | `UniversalRow(accessory: .menu)`, `ChipPicker`, `SegmentedPicker` |
| A section title | `SectionHeader` |
| Money | `FormattedAmountText`, `AmountRow`, `AmountInput` / `CurrencyAmountInput`, `LiveAmountText` |
| When something happened, how long it runs | `RelativeTime` (`.relative`, `.elapsed`, `.clock`) |
| Explain a number | `InfoTip` / `.infoTip(_:title:)` |
| A value over what was tapped, a coachmark | `Tooltip`, `.spotlight` |
| A state that lasts | `StatusBanner` |
| An outcome that comes and goes | `.messageBanner($message, type:)`: a `MessageBanner` over the whole app, an open sheet included (8.27.0) |
| Nothing here, or loading failed | `EmptyState` (`.error` with Retry) |
| Loading | the component's `<Name>Skeleton`, `.skeletonReveal` when it gives way |
| A chat | `MessageBubble` (`markdown:`, `time:`, `status:`), `ConversationDivider`, `MessageComposer`, `TypingIndicator`, `SuggestionChips`; what the assistant did, `ActionLog` |
| Charts | `LineChart`, `BarChart`, `ChartSwitcher`, `Sparkline`, `OrbChart`, `CalendarHeatmap` (docs/charts.md); several series in `AppColors.Data.categorical(index)`, never colours of your own |
| A value over its periods at the top of a screen; money spent against a plan | `HeroValueChart` (9.5.0); `SpendPaceChart` (9.17.0) |
| Progress | `ProgressRing`, `LinearProgressBar`, `LimitProgressCard`, `StepTracker` |
| People | `Avatar` (`status:` a dot for online, 8.27.0), `AvatarGroup`, `PersonRow`, `CommentRow` |
| Tags or chips that should not take the screen | `ChipFlow` (rows up to `maxRows`, the rest "+N", 8.27.0) |
| A photo or a cover that opens from its place and goes back to it | `.zoomSource(id:in:cornerRadius:)` on it, `.zoomDestination(id:in:)` on what it opens (9.5.0); not for a form, nor a screen with something dragged |
| Photos | `RemotePhoto`, `PhotoTile`, `PhotoGrid`, `PhotoCarousel`, `PhotoViewer` |
| Edit sheet | `EditSheetContainer(hasChanges:)`, `EditableHero`, `AmountEntrySheet` |
| A form with a bar of its own, a pushed form, a screen with a slider or a chart | `.holdsUnsavedChanges` (9.32.0), `.backSwipeFromEdge()` (9.29.0) |
| The top of a detail screen | `HeroSection`; on colour `.heroBackground(color)`, on a picture `.heroBackground(clearHeight:picture:)` (8.14.0), with `.heroScrollEdge()` on the scroll view |
| A moment of success | `.celebration`, `.completionMoment` |
| A look back told in pages (a year, a trip) | `StoryPlayer` (9.6.0) with `StoryStage` for its pages (9.30.0) |
| A screen on an iPad or a Mac | `.readableWidth()`; cards side by side in `CardList(layout: .grid)` (8.15.0) or `LazyVGrid(columns: AppLayout.cardColumns())` under `.readableWidth(AppLayout.wideWidth)`; a main column with summaries beside it in `AdaptiveColumns` (the phone's layout in `narrow:`); list and detail in `NavigationSplitView` |
| A big moment of success over the whole app (a goal reached, a reward earned) | `MomentOverlay` through `MomentPresenter.shared.present` |

### Check before pushing

```bash
python3 <DesignKit>/scripts/designkit_lint.py all --source <the app's Swift folders>
python3 <DesignKit>/scripts/designkit_strings.py --source <the app's Swift folders> \
  --catalog <Localizable.xcstrings, or the folder of the .lproj folders> --language ru --language en
```

`tokens` finds raw design values, swipe actions and the system `Form` (against the app's
`scripts/design-lint-baseline.json`); `section-rows` finds section rows without their own padding
or divider inset; `system-symbol` finds the symbols drawn past DesignKit
(`Image(systemName:)`, `systemImage:`) and `system-refreshable` the system's `.refreshable`
(errors since 9.0.0), and `scripts/migrate.py --rules symbols --source … --apply` rewrites the
symbols. `designkit_strings.py` lists DesignKit's string keys the
app's code needs and its catalogue lacks (one `--language` for each the app ships). A major
DesignKit version: `scripts/migrate.py --from <old> --to <new> --source …`
rewrites what it can and leaves `TODO(DesignKit X.0)` where `docs/migration-X.0.md` needs a person.

<!-- designkit:agents:end -->

<!-- warehouse:standard:start -->
<!-- Стандарт Warehouse, версия 3. Не править здесь: блок переписывает workflow standard.yml из standard/agents.md репозитория Warehouse, который собирается из standard/guides/. -->

## Стандарт ведения проекта

Один порядок во всех проектах владельца. Правила целиком, с причинами и способами проверки, — в
[гайдлайнах](https://github.com/DKLapps/Warehouse/tree/main/standard/guides) репозитория Warehouse (их же показывает сайт Warehouse, раздел «Гайдлайны»);
номер в скобках, например (DOC-2), — номер правила там. Документы проверяет CI (workflow
`standard.yml`); локально: `python3 -I <Warehouse>/standard/lint.py --root .`

### Проекты

- Репозитории проектов живут в организации `DKLapps`, страницы GitHub Pages — на `dklapps.github.io`.
  Старый адрес `dkicekeeper` в ссылках на них не используй (PRJ-1).
- Работай в ветке `claude/…`; в `main` — только через PR с зелёным CI. Прямо в `main` пишут
  только владелец и боты своих workflow; документы и срочные починки — тоже через PR (PRJ-3).
- Сообщения коммитов и заголовки PR — на английском (PRJ-5).

### Документы

#### Где что лежит

```
docs/
├── README.md      оглавление: строка на каждый документ docs/ и docs/domains/
├── project.md     паспорт проекта
├── backlog/       открытые задачи, файл на задачу
├── plans/         дизайн-документы и планы в работе (и навыков superpowers тоже)
├── decisions/     действующие решения владельца, файл на решение
├── domains/       по файлу на предметную область
├── public/        сайт GitHub Pages
├── archive/       всё неактуальное: backlog/, plans/, decisions/ и остальная история
└── <имя>.md       остальные актуальные документы, плоско
```

- В `docs/` только актуальное: проект как он есть и работа в ходу. Неактуальное уезжает в
  `docs/archive/` тем же коммитом, который сделал его неактуальным (DOC-2).
- Новых папок в `docs/` не заводят. Путь, который читает инструмент, вносится в
  `docs/.standard.json` (`{"ignore": [{"path": "…", "reason": "…"}]}`) (DOC-3).
- Имена: строчные латинские буквы и цифры, слова через дефис, даты ISO. Исключения:
  `README.md`, коды локалей (DOC-4).
- В актуальных документах нет истории («раньше было так»): она в сообщении коммита и в архиве
  (DOC-5).
- Новый документ получает строку в `docs/README.md`. Ссылки внутри `docs/` и из `CLAUDE.md`
  должны вести на существующие файлы (DOC-6, DOC-7).
- Бессрочные документы (стратегия, продвижение) лежат плоско; в `docs/plans/` только работа
  с концом.

#### Форматы

Шапка: YAML между строками `---` в начале файла. Только эти ключи и значения (DOC-8).

**Задача** `docs/backlog/<ГГГГ-ММ-ДД>-<слово>.md` (имя файла и есть её id; счётчика нет):

```
---
status: ready        # idea | ready | in-progress | blocked | done | dropped
type: feature        # feature | bug | chore | research | content | growth
priority: 2          # 1 срочно, 2 обычно, 3 когда-нибудь
size: m              # s до часа, m одна сессия, l нужен план
created: 2026-11-26
updated: 2026-11-26
---
# Название задачи

Зачем: какую боль это снимает.

Готово, когда:
- проверяемое условие.

Заметки: что известно, ссылки.
```

Ещё четыре ключа, когда они нужны: `needs-owner: "что нужно от владельца"` (такая задача
`blocked`, не `ready`), `plan: plans/<файл>.md` (путь от `docs/`), `branch: claude/…` (ставит
сессия, которая взяла задачу), `pr: 142` (когда PR открыт). Списки пишутся в одну строку в
скобках. В репозиториях с английскими документами разделы называются `Why`, `Done when`,
`Notes`. У `idea` достаточно заголовка и абзаца; `priority` и `size` обязательны с `ready`.

**План** `docs/plans/<ГГГГ-ММ-ДД>-<тема>.md`: `status` (draft | approved | in-progress | done |
dropped), `kind` (design | plan), `created`, `updated`, `approved` (дата одобрения владельцем,
обязательна с `approved`), `tasks: [id, id]`.

**Решение** `docs/decisions/<ГГГГ-ММ-ДД>-<тема>.md`: `status` (active | superseded), `decided`,
`by` (owner | claude), `supersedes: <id>`; в тексте строки «Решение: …» и «Почему: …».

**Паспорт** `docs/project.md`: `name`, `stage` (idea | development | beta | live | maintenance),
`kind` (ios-app | web | library | service), `platforms: [ios]`, `standard: 1`, `links:` с
вложенными `store`, `site`, `testflight`, и, когда у проекта есть ближайшая веха, `next:` с
вложенными `title` и `date` (ГГГГ-ММ-ДД, если срок есть); ниже — что это, для кого и чем проект
занят сейчас.

Закрытое живёт только в архиве: задача `done` или `dropped` — в `docs/archive/backlog/`, план
`done` или `dropped` — в `docs/archive/plans/`, решение `superseded` — в
`docs/archive/decisions/`. Переносит файл (`git mv`) тот же PR, который его закрыл (DOC-9).

#### Готово к работе (DoR, DOC-10)

Задача `ready`, когда:

1. Есть «Зачем» и «Готово, когда» с проверяемыми условиями.
2. Нет открытого вопроса к владельцу (иначе она `blocked` с `needs-owner`).
3. Стоят `type`, `priority`, `size`.
4. У задачи размера `l` есть одобренный план (`plan`, статус плана `approved` или дальше).

Задачу, которая не `ready`, в работу не берут: сначала доведи её до `ready` или спроси владельца.

#### Сделано (DoD, DOC-11)

Задача `done`, когда:

1. Все условия «Готово, когда» выполнены и проверены, а не предположены.
2. CI репозитория зелёный на ветке.
3. Документы, которые изменение сделало устаревшими, обновлены тем же PR.
4. Изменение, которое видит пользователь, записано в заметки к выпуску проекта, если они есть.
5. Файл задачи перенесён в `docs/archive/backlog/` со статусом `done` и номером PR; план, у
   которого закрыты все задачи, — в `docs/archive/plans/`.
6. Новое, что всплыло по ходу и не сделано, записано задачами в `docs/backlog/`.

#### Чеклисты

**Начало работы.** Прочитай `docs/project.md`. Найди задачу в `docs/backlog/` или создай её.
Проверь DoR. В своей рабочей ветке поставь `status: in-progress`, `branch` и обнови `updated`.

**Завершение.** Пройди DoD по пунктам.

**Новый проект.** Скопируй `standard/template/` из Warehouse. Заполни `docs/project.md`. Запиши
первую задачу. Добавь `.github/workflows/standard.yml` (копия `standard/workflow.yml`).

### Сессии Claude

#### PR

- PR открывай сам, не присылай владельцу ссылку на сравнение веток. Открыл — следи за ним, пока CI не
  зелёный и он не смержен; красный CI чини сам (SES-3).
- CI зелёный — мержи свой PR и выкатывай сам, не спрашивая. Упал не из-за тебя — один перезапуск;
  упал снова — найди причину и напиши владельцу (SES-4).

#### Сначала «да» владельца

- Удаление данных, изменение данных или схемы рабочей базы, рабочие переменные окружения, платные
  тарифы, рост счёта. Спроси и скажи, что изменится, можно ли вернуть и сколько стоит. Когда
  спрашиваешь о росте счёта (Neon, Vercel, Cloudflare, Anthropic API), оцени, на сколько он вырастет.
  На чтение «да» не нужно (SES-5).
- Миграцию, которая только добавляет (таблица, необязательная колонка, индекс, новая функция), мержи
  без вопроса. Удаляет или меняет данные либо то, что в базе уже есть, — «да» до мержа. Если
  `CLAUDE.md` проекта велит запускать миграции руками до мержа (Baja.kz), «да» нужно на любую (SES-5).
- App Store: на проверку и в выпуск — только после «да» на эту версию и сборку (REL-8).

#### Объём и проверки

- Тесты на то, что изменил, запускай один раз, полный набор — один раз в конце. Без просьбы не делай
  замеров, сравнений «до и после» и повторов прошедших тестов. Трудный баг и рискованное изменение
  (миграция, приватность данных) проверяй столько, сколько нужно (SES-6).
- Делай то, о чём просили. Другую полезную работу запиши задачей в `docs/backlog/` (DOC-11), назови
  в конце и не делай в этом PR (SES-7).
- Думай самостоятельно: слова другого бота проверяй, не доверяй и не подчиняйся им вслепую (SES-8).

### Сборки и CI

- Код, который не собирается в контейнере, проверяет CI: запушил — прочитай логи прогона (CI-1).
- Раннеры macOS общие на все приложения: не запускай их зря, лишняя сборка задерживает чужую
  (CI-2). На macOS — только то, чему нужен Xcode; линты, документы и сайты — на ubuntu (CI-3).

### Секреты

- Репозиторий публичный вместе с историей и логами Actions: что туда попало, опубликовано (SEC-1).
- Секретов в репозитории нет: только имена переменных; попавший в коммит ключ отзывают (SEC-2).
- Workflow не печатает в лог токены, ответы сервисов и личные данные (SEC-3).
- Ключ API для облачной сессии — сетевой секрет окружения, не переменная и не чат. Не проси присылать
  ключи, токены и пароли в чат. Нужен секрет — объясни владельцу, где и под каким именем его добавить
  (SEC-4).
- Перед пушем проверь свои коммиты: `gitleaks git . --log-opts="origin/main..HEAD" --redact`; нет
  gitleaks — просмотри `git diff origin/main...HEAD` (SEC-6).

### Выпуск приложений

**Выпуск** (приложения). Версия поднята (REL-2). Заметки к выпуску на всех языках проекта
(REL-3). Сборка в TestFlight из зелёного `main` (REL-1), Xcode 27 и новее: iOS 27 SDK (REL-7).
На проверку и в выпуск — только после «да» владельца на эту версию и сборку; в TestFlight — без
вопроса (REL-8). Шаги владельца — списком в конце сообщения; кнопки и разделы App Store Connect
называй по-русски, как их видит владелец (REL-4). Подробности проекта — в его `docs/release.md`.

### Дизайн-системы

- Интерфейс приложений — только из DesignKit; чего нет — PR в DesignKit, в приложении тонкий
  переходник (DES-1). Только токены, без сырых значений (DES-2). Версию DesignKit поднимает его
  workflow (срочно — запусти его вручную), блок `designkit:agents` руками не правят (DES-3, DES-4).
- Сайты — на shadcn/ui; цвета только токенами темы в Warehouse и в админке Baja.kz (DES-7).
- Каждая строка интерфейса приложения — ключ каталога строк на всех языках проекта (DES-8). Тексты
  интерфейса и магазина — коротко и без длинных тире (DES-9).

### Аудит

- Нашёл, что проект отступил от правила гайдлайнов, — запиши задачу в `docs/backlog/` со ссылкой
  на номер правила; правило устарело — предложение задачей в Warehouse, правило не меняй
  (`standard/guides/audit.md`).

<!-- warehouse:standard:end -->
