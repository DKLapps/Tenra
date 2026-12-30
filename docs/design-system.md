# Design system: Tenra on DesignKit

Tokens and shared components live in the **DesignKit** package
([github.com/DKLapps/DesignKit](https://github.com/DKLapps/DesignKit)), shared with Dalada.
This file covers what is Tenra's own: how the app wires DesignKit, which views stay in Tenra and
why, how its screens are built, and its rules for amounts, dates, categories and motion. For a
token, a modifier or a component, read DesignKit's docs (§1).

*Checked against the code on 2026-10-15, DesignKit 4.12.0 (design-system audit of everything since 1.5).*

## Contents

1. [Where things live](#1-where-things-live)
2. [DesignKitBridge](#2-designkitbridge)
3. [What stays in Tenra](#3-what-stays-in-tenra)
4. [Screen patterns](#4-screen-patterns)
5. [Amounts](#5-amounts)
6. [Dates, categories, transaction colours](#6-dates-categories-transaction-colours)
7. [Motion and effects](#7-motion-and-effects)
8. [Checklist for a UI change](#8-checklist-for-a-ui-change)

---

## 1. Where things live

| Looking for | Read in DesignKit |
|---|---|
| Tokens (`AppColors`, `AppSpacing`, `AppRadius`, `AppIconSize`, `AppTypography`, `AppAnimation`), modifiers (`cardStyle`, `screenPadding`, `filterChipStyle`, …), every component with its skeleton, the decision trees, the `cardStyle` padding contract, haptics, formatting internals | [design-system.md](https://github.com/DKLapps/DesignKit/blob/main/docs/design-system.md) (§0 is the inventory, §0.1 the host hooks) |
| Springs, transitions, effects, Reduce Motion, `AmbientMotionGate` | [motion.md](https://github.com/DKLapps/DesignKit/blob/main/docs/motion.md) |
| Charts, gauges, progress | [charts.md](https://github.com/DKLapps/DesignKit/blob/main/docs/charts.md) |
| Package and SwiftUI layout traps | [gotchas.md](https://github.com/DKLapps/DesignKit/blob/main/docs/gotchas.md) (Tenra's own: [gotchas.md](gotchas.md)) |
| Names that changed in 2.0 and were removed in 3.0 | [migration-2.0.md](https://github.com/DKLapps/DesignKit/blob/main/docs/migration-2.0.md), [migration-3.0.md](https://github.com/DKLapps/DesignKit/blob/main/docs/migration-3.0.md) |
| Localization keys the components read from Tenra's strings | [localization-keys.md](https://github.com/DKLapps/DesignKit/blob/main/docs/localization-keys.md) |

**What a component looks like:** the **DesignKit Gallery** app in TestFlight. Every public
component has a page with its styles, its states (the "Loading" state is its skeleton) and
controls for its parameters, in light and dark.

**Version.** Tenra pins an exact DesignKit version (`Tenra.xcodeproj` → Package Dependencies).
The **DesignKit update** workflow (`.github/workflows/designkit.yml`) checks for a new release
daily, builds, runs TenraTests and commits the bump to `main`. What each version added and
changed, and how to move to it, is DesignKit's
[CHANGELOG.md](https://github.com/DKLapps/DesignKit/blob/main/CHANGELOG.md) (the same text
is its release notes and the Gallery's Updates screen). A visual change is listed under
**Changed**, and the changed snapshot PNGs in its PR show exactly what changed: check it on
device.

**A shared component or token changes by DesignKit PR**, never by a copy in Tenra. DesignKit's CI
builds Tenra and Dalada against the change. Develop with Xcode's local package override: drag a
DesignKit checkout into the project.

**No raw design values** (`scripts/designkit_lint.sh`, CI `design-lint`): colours, fonts,
spacing, radii and animations come from the tokens. The baseline is empty, so any literal fails;
a justified exception carries `// design-lint:ignore <reason>`. A category's stored hex is data,
not a design value. The baseline is `scripts/design-lint-baseline.json`; after cleaning one up, lower
it: `scripts/designkit_lint.sh tokens --update-baseline`. The script runs DesignKit's own checks at the
pinned version, swipe actions and the system `Form` included.

**Rows of a glass section** (`scripts/designkit_lint.sh`, CI `design-lint`): a
`FormSection` or `CardList(layout: .section)` puts its rows back to back, so each row pads itself
vertically, else its text lies on the dividers (DesignKit's rows do, 12 pt above and below:
`UniversalRow` `.standard` and `.info`, `TransactionRow`, `ScheduleRow`, `ItemRow`; a custom row takes
`.padding(.vertical, AppSpacing.md)`; the rhythm of a list: §4 Entity detail), and a `Button`,
`NavigationLink` or `Link` around a row with a leading icon carries
`.rowDividerInset(_:)`, which its label keeps to itself. In a stack that spaces its rows an
`ItemRow` takes `verticalPadding: 0` (Ten's recent chats, a fact in a reply card). A justified
exception carries `// section-rows-lint:ignore <reason>`.

---

## 2. DesignKitBridge

[`Tenra/Utils/DesignKitBridge.swift`](../Tenra/Utils/DesignKitBridge.swift) is the seam:

- **Re-exports** `DesignTokens`, `DesignSupport` and `DesignComponents` (`@_exported import`):
  every Tenra file and TenraTests see DesignKit with no per-file imports.
- **`DesignKitBridge.configure()`**, called once from `TenraApp.init()`, wires the host hooks:

  | Hook | Tenra's side |
  |---|---|
  | `DesignKitFonts.registerIfNeeded()` | Inter from DesignKit's bundle; Tenra has no font files or `UIAppFonts` |
  | `DesignKitLogoLoader.loader` | `LogoService.logoImage(brandName:)`: brand logos in `Icon(source: .brandService)`, `.heroAccentGlow`, `DominantColorExtractor` |
  | `DesignKitCurrencyConverter.convert` / `.convertSync` | `CurrencyConverter` (async, and instant from cached rates while the user types) |
  | `DesignKitLogoCatalog.sections` / `.search` / `.domainSuffixes` | `ServiceLogoRegistry` for the icon picker's brands tab; typed names try `.com` and `.kz` |

  `DesignKitTheme.accent` keeps DesignKit's default, system indigo (= Tenra's `AccentColor`):
  Tenra's look is DesignKit's reference.

  `DesignKitTheme.surface = .fill` (the owner's decision of 2026-12-22; translucent since DesignKit
  9.16.0): cards, sections, chips, tiles, banners and icon plates are a grey layer, as in Dalada
  and Platina, not Liquid Glass; a card on a card or on colour stays visible. Controls (`DSButton`, `ChartSwitcher`, the date buttons, the voice button)
  and the chrome over content (`MessageComposer`, Ten's badge in a chat, the system's bars) stay
  glass. Home's cards are `.frosted` (DesignKit's grey made translucent over a blur, 40% in light
  and 50% in dark since 9.20.0) while it has a gradient or a wallpaper behind it (`ContentView`);
  the year in review keeps glass cards on its auroras (`.surfaceStyle(.glass)`). The category circles (`CategoryGridView`, `CategoryChip`)
  stay glass too; hero icons and the action circles under a hero are glass in DesignKit itself.

  `DesignKitTheme.symbols = .phosphor` (DesignKit 8.29.0, the owner's decision of 2026-12-09):
  every symbol DesignKit draws by name (`Icon`, its components, `Image(symbol:)`,
  `Label(_:symbol:)`, `symbol:` on `Button`, `Menu`, `Toggle`, `Tab`) is Phosphor's pair for it,
  or Apple's symbol where Phosphor has none. Names stay Apple's in code and data (CoreData,
  CSV, `IconSource.sfSymbol`). The Phosphor catalog is the `DesignKitPhosphor` product, linked
  in the Tenra target and in TenraWidgets; the widget extension sets the same in
  `TenraWidgetsBundle.init()`. `IconPicker` offers only the symbols with a pair (8.32.0); a
  category icon picked earlier without one still draws as Apple's.
- **Tenra's colours of money**, `Color.income`, `.incomeText` and `.transfer` (DesignKit 8.21.0
  deprecated `AppColors.income`, `incomeText`, `expense` and `transfer`, which were Tenra's; the
  values are the same). Money out is `AppColors.Text.primary`, not red. DesignKit's components
  draw money in and a rise in `Status.positive` unless Tenra passes its green:
  `PayoffProgressCard(progressColor: .income)` (debts, goals, loans), `ScheduleRow(doneColor:
  .income)` (the amortization schedule), `TrendBadge(color:)` for an asset's rise, and the
  insights' own `InsightTrend.trendColor`. The cards that build them inside (`CashFlowCard`,
  `ComparisonCard`, `HoldingCard`, `MetricCard`) take no colour: their rises and income are the
  system green, the owner's choice of 2026-11-25.
- **Adapters over Tenra models**, as extensions: `AppColors.Data.color(for:opacity:customCategories:)`
  and `(store:)` (custom category colours), the `IconSource` brand registry,
  `DonutSlice.from([CategoryBreakdownItem])` and `.from([SubcategoryBreakdownItem], baseColor:)`,
  `LimitProgress(BudgetProgress)` (a budget as a ring), and `InsightsStatCard where Trend ==
  InsightsStatTrend` (the stat card's sparkline).

---

## 3. What stays in Tenra

Every component that can be generic lives in DesignKit, even if only Tenra uses it (owner's
decision, 2026-10). `Tenra/Views/Components/` keeps two kinds of views:

- **Adapters**: a view under its old Tenra name that maps a Tenra model onto a DesignKit
  component and keeps the tap, navigation and VoiceOver copy. No layout of their own.
- **Parts of screens and flows**: views that read a store, a ViewModel, a service or
  `AppCoordinator`, or drive navigation (`AccountsCardView`, `TransactionCard`, `LoanPaymentView`,
  selectors that load data).

A component moved to DesignKit takes text, numbers, dates, colours, icons, closures and
`@ViewBuilder` slots, never a Tenra model, and gets a **context-neutral name and API**: any app can
use it (a "loan card" becomes a card with a title, an amount and a progress; the `LoanInfo` mapping
stays here as an adapter, an `init(loan:)`-style convenience init). The porting checklist is in
DesignKit's CLAUDE.md; the move must be pixel-identical (snapshot tests in DesignKit, device check
here).

Two adapters are more than a mapping: `Charts/PeriodChartAdapters.swift` lets the insight screens
use DesignKit's `LineChart` / `BarChart` / `ChartSwitcher` / `HeroSparkline` / `Sparkline` and keeps the
`granularity:` / `currency:` call-site signatures ([domains/charts.md](domains/charts.md));
`Input/SubscriptionCalendarView.swift` is `MonthCalendar` with subscription logos as markers and the
period total in the header.

No per-feature icon-style wrappers (an `InsightIconStyle`): reuse `Icon` with the canonical style,
`Icon(source:, size: AppIconSize.Tile.sm)` for logos, like `AccountRow`, or
`.circle(size: AppIconSize.Tile.sm, tint: .monochrome(color), backgroundColor: color.opacity(0.15))`
for coloured category icons, like `CategoryRow`. No hand-rolled card or row shells: `FinanceCard`,
`UniversalRow` and the shared sub-components (the row and card contracts in DesignKit's
`docs/design-system.md`). In an audit tell `#Preview` blocks from production code: an inconsistency in
a preview is not a drift.

| Folder | Adapters (→ DesignKit component) | Screen parts |
|---|---|---|
| `Cards` | `AccountCard` → `BalanceCard`, `AccountWalletCard` → `WalletCard`, `CategoryChip` → `ProgressRingTile`, `CategoryGradientBackground` → `AuroraBackground`, `HealthScoreCardView` → `ScoreCard`, `HealthScoreHeroCard` → `ScoreGaugeCard`, `HealthScoreWeightingCard` → `WeightBreakdownCard`, `HealthComponentCard` → `TargetProgressCard`, `InsightFormulaCard` → `CalculationCard`, `InsightsCardView` → `MetricCard`, `InsightsTotalsCard` → `TotalsCard`, `LoanCard` / `GoalCard` / `DebtCard` → `PayoffProgressCard`, `AssetCard` → `HoldingCard` (8.2.0), `SavingsRateHeroCard` / `LargeTransactionHeroCard` / `BudgetHeadroomHeroCard` → `ScoreGaugeCard`, `PeriodComparisonCard` → `ComparisonCard`, `SubscriptionCard` → `RecurringPaymentCard`, `TransactionCardView` → `TransactionRow`, `TransactionsSummaryCard` → `CashFlowCard` | `TransactionCard` (tap → edit, context menu), `HistoryTransactionsList`, the Finances cards (`AccountsCardView`, `DepositsCardView`, `AssetsCardView`, `UpcomingPaymentsCardView`, `SubscriptionsCardView`, `LoansCardView`, `GoalsCardView`, `DebtsCardView`, `CategoriesCardView`, `SubcategoriesCardView`) |
| `Charts` | `PeriodChartAdapters` (`PeriodDataPoint: ChartPoint`, `PeriodChartSeries` → `ChartSeries`) | |
| `EntityDetail` | | `EntityDetailScaffold` |
| `Feedback` | `AnimatedTranscriptionText` → `StreamingText`, `InsightTrendBadge` → `TrendBadge`, `LoanTypeBadge` / `LoanMonthStatusBadge` → `Badge`, `StatusIndicatorBadge` (status mapping) | `ExportActivityView` |
| `Forms` | `EditableHeroSection` → `EditableHero`, `MoneyEntrySheet` → `AmountEntrySheet` (4.14.0; AppSettings' currencies and the quick-access sheet) | `BudgetSettingsSection`, the loan and deposit sheets |
| `Headers` | | `InsightsSectionView` |
| `History` | | `GroupedTransactionList` |
| `Icons` | `IconPickerView` → `IconPicker` | |
| `Input` | `AccountRadioButton` → `SelectableBalanceCard`, `AmountInputView` → `CurrencyAmountInput`, `CurrencySelectorView` → `CurrencyPickerMenu`, `SubscriptionCalendarView` → `MonthCalendar`, `SubcategorySearchView` → `SearchablePicker` (8.9.0) | the filter sheets, the selectors, carousels and grids that load data, `HomeBackgroundPicker`, the import sheets |
| `LinkPayments` | | `LinkPaymentsView` |
| `Rows` | `AccountRow` / `CategoryRow` / `CategoryBreakdownRow` → `AmountRow`, `AmortizationScheduleRow` → `ScheduleRow`, `BudgetProgressRow` → `LimitProgressCard`, `HistoryEntryRow` → `AmountRow`, `MenuOptions.swift` (the menu options of `RecurringFrequency`, `RecurringOption`, `LoanType`, `ReminderOption` for `UniversalRow(accessory: .menu)`; `MenuPickerRow` domain inits before DesignKit 7.0.0) | `PeriodBreakdownRow`, `MerchantChoiceRow` (a merchant to pick: its logo, name and payments, `SelectionIndicator`; "Combine points" and the form's merchant picker), `TransactionMerchantRow` (the transaction forms' "Merchant", [domains/intents.md](domains/intents.md) §6) |

Each file's header comment names what it adapts. Tenra keeps its screens over its own models by
choice: filter sheets, home sections, transaction lists, entity detail screens, the lock screen,
`PremiumLockedView`.

---

## 4. Screen patterns

Build a new screen from the closest pattern. Every one is made of DesignKit pieces; the structure
is Tenra's.

DesignKit pieces on Tenra's screens that are easy to miss (DesignKit's `docs/adoption.md` lists
what is still unused and where it could go):
- `StatusBanner`: an error that stays in the layout where it happened. A statement or receipt the
  import tab could not read (`PDFImportCoordinator`), a CSV import that failed to save
  (`CSVImportResultView`), an automatic backup that failed, until a backup succeeds
  (`CloudBackupsView`, `CloudSyncViewModel.automaticBackupFailure`).
- `HeroSymbol`: the import tab's picture and the CSV import's result.
- `StepTracker`: the CSV import's sheets (`CSVImportSteps`: preview, columns, import; all done on
  the result).
- `.spotlight` with `FeatureTourState`: once, the first launch's hint on Home's categories for a
  person without transactions (`ContentView.showCategoryHintIfNeeded`): Home dims, the grid stays
  lit (`.spotlightAnchor`) with the message beside it, a tap lifts it. It waits while Ten's
  first-entry card shows. The voice orb's hint is the same (`VoiceInputView`).
- `NoticeCard(choices:)`: Ten's first-entry card on Home (`FirstEntryCard`), only while nothing is
  recorded: the first three expense categories as chips, each opening the add form. While it shows,
  the auto-capture card and the hint on the categories wait; ✕ hides it for good. Written on the
  phone, so it needs neither the consent nor Ten's answers.
- `DateButtonsStyle.save` in the add form (`TransactionAddModal`): "Save" with the day in a menu for
  someone who had no records when Home first loaded them, "Yesterday / Today / Date" for everyone
  else. Decided once and kept (`EntrySaveStyle`), so nobody's buttons change; the other forms keep
  the day buttons.
- The onboarding welcome (`OnboardingWelcomeStep`): DesignKit's `LoopOnboardingHero` at 140 pt
  (`WelcomeHeroMetrics`), a fresh hero per slide (`.id` + `.blurReplace`), Ten
  (`ParticleCreature`) as the hero of its slide where the assistant runs. Slides: auto-capture,
  Ten, everything in one place, privacy.
- `SelectableBalanceCard(newAmount:)`: what the account will hold, on its card in a transfer, a top-up and
  the add form (an income or expense dated today or earlier, `TransactionAddCoordinator.balanceAfter`).
- `SpentBudgetText`: the category screen's budget row.
- `.sparkleBurst`: money put towards a goal (`GoalDetailView`); reaching it celebrates instead.
- `SearchablePicker` (8.9.0): the subcategory picker of the transaction forms
  (`SubcategorySearchView`, from the add and edit forms, an account's top-up, a loan payment, the
  voice confirmation and a merchant's category): the person's subcategories in a glass card, the
  system search narrowing them, "Create “…”" first for a name none has (`picker.create`, and
  `picker.noResults` when nothing matches). Several are picked for a transaction, each one
  picked is linked to the transaction's category; from a category's subcategories
  (`SubcategoryReorderView`) one is picked to link, only those not linked yet, and the sheet
  closes. Unlinking is that screen's long press. The category itself stays the form's chip row
  (a category is made with its icon and colour in `CategoryEditView`, not from a typed name), and
  link payments pick transactions, which need their amounts and days (`LinkPaymentsView`).
- `ConversationDivider` (8.9.0): the day lines in Ten's chat (`AssistantChatView`). A thread
  that is not all from today (one kept from another day and picked up again) has a line over
  the first question or attachment of each day: "Yesterday", "3 November"
  (`AssistantViewModel.dayStarts`, the day through `DesignKitDateFormat.day`). Every message of a
  kept thread keeps when it was added (`AgentConversation.dates`, docs/domains/assistant.md §7);
  a thread kept before that has no lines until its next question, which starts a day.
- `AccessibilityAnnouncer` (8.9.0): an outcome nothing on screen says is spoken to VoiceOver.
  "Saved" (`common.saved`) when a form closes on save: the add form, a transaction's edit, an
  account's top-up or transfer; "Import complete, N operations" when a statement's review closes
  on import (`ImportTransactionPreviewView.importedAnnouncement`). Backups, restores and
  Settings' actions speak through their `MessageBanner`, and a screen that stays (the CSV
  import's result) is read where it stands. The voice screens announce nothing: the microphone
  listens again right after a save and would hear it.
- DesignKit 8.3.0's charts: `.chartDisplayOptions` once on `MainTabView` (`ChartOptionsHost`, the
  person's options in a menu by every `ChartSwitcher`'s zoom), `chartIsPartial` on the current
  period, a year ago and the spending forecast (`PeriodChartSeries.chart(in:)`), the category
  screen's 12 months with its budget line, and "By day" (`SpendingByDaySection`):
  `CalendarHeatmap`, a weekday `BarChart(selection:)`, `MiniBars` on its feed card
  (docs/domains/charts.md).
- `OptionCardPicker` (a carousel of large previews since DesignKit 6.0.0): Home's background
  (`HomeBackgroundPicker`), the option's settings under the carousel; a photo is applied once one
  is picked.
- Through DesignKit's own components, not called directly: `ChartSelectionBanner` and
  `ChartZoomControls` (in `LineChart`, `BarChart`, `ChartSwitcher`), `.chartDrawIn`,
  `AmountComparisonBar` (in `CashFlowCard`), `OnboardingStepIndicator` (in
  `OnboardingPageContainer`).

Every `NavigationStack` carries `.softScrollEdges()` (DesignKit 5.4.0), a sheet's and a
full-screen cover's too, since a stack in a sheet does not take it from the screen under it: built
with Xcode 27 the edge under the navigation bar and the tab bar as it comes on iOS 27 is hard, an
almost opaque plate with a line (its gotchas.md). On iOS 26 and in an Xcode 26 build it names
nothing (the cloud builds use Xcode 27 since 2026-10-21). DesignKit's sheets (`EditSheetContainer`, `DateRangePickerSheet`,
`IconPicker`, …) carry their own. A new `NavigationStack` gets it too.

A bar over scrolling content (`safeAreaBar`) names its edge style on the scroll view: built with
Xcode 27 the style as it comes is hard, a plate with a line (DesignKit 5.1.0, its gotchas.md).
`.scrollEdgeEffectStyle(.soft, for: edge)` everywhere, except the hard top over Ten's chat thread
(the owner's choice, named on its scroll view, so the stack's soft edge does not reach it);
DesignKit's own bars (`.dateButtonsSafeArea`, `IconPicker`, `.heroScrollEdge()`) name theirs.
A segmented control that switches the whole screen is such a bar under the navigation bar
(Categories' Expenses / Income): the bar's blur goes on under it and it stays while the list
scrolls. An account's Transfer / Top-up stands in the navigation bar itself, in the title's place
(the owner's choice, 2026-12-29): that form needs the height for its keypad. A picker that is a form's field (a
debt's direction, a voice entry's type, a loan repayment's strategy, the loans filter) stays in
the content.

### Closing a form

The owner's rule of 2026-12-29 (after the App Store review of 19 Dec 2026 on forms that moved under
the finger): **no screen with something typed closes by a missed swipe.**

- **Nothing typed**: the screen closes by any gesture, at once.
- **Something typed or picked**: a sheet stays under a swipe down, and a pushed form goes back by a
  swipe from its edge, not from its middle. ✕ and the back button close at once, with **no question**
  (the owner's word of 2026-12-30: that the screen does not go by a swipe is enough). A sheet over
  `EditSheetContainer` passes `hasChanges:`; a form with a bar of its own has DesignKit's
  `.holdsUnsavedChanges(_:)`. `MoneyEntrySheet` has it inside.
- **What counts as a change** is compared with what the form opened with (`FormBaseline`, or the
  coordinator's `hasUnsavedInput` / `hasUnsavedChanges`, which have tests). What Tenra fills in by
  itself is none: a suggested account, its currency, a kind's icon. On a new record the account
  cards are none either: they pick by scrolling. The day is none where the date buttons save it.
  Amounts are compared as numbers (`FormInput.amount`). A filter or a period sheet holds nothing.
- **Something dragged sideways** (the background's slider, account and category cards, a chart, a
  pager) on a pushed screen: `.backSwipeFromEdge()`, so going back works from the edge and by the
  button only. iOS 26 goes back by a swipe from anywhere otherwise.
- **No zoom into such a screen**: a screen opened by `.navigationTransition(.zoom)` closes by a
  swipe from anywhere and nothing holds it. Zoom stays for screens to look at: an account, a
  deposit, a subscription.
- **Every sheet has a ✕** (or its own close button); a form shown both ways takes `isSheet:`
  (`AccountActionView`, `LinkPaymentsView`).
- Ten's chat keeps the typed question (`AssistantViewModel.draft`).

### Entity edit sheet (hero form)

`AccountEditView`, `CategoryEditView`, `SubscriptionEditView`, `DepositEditView`, `LoanEditView`,
`OnboardingAccountStep`.

```
EditSheetContainer(title:, hasChanges:, wrapInForm: false, onSave:, onCancel:)   ✕ and ✓ in the toolbar
└── ScrollView
    └── VStack(spacing: AppSpacing.xl)
        ├── EditableHeroSection(…)           icon (opens the picker), name, optional amount
        ├── FormSection(header:) {           a glass card of rows; DesignKit 8.0.0 draws the
        │   UniversalRow(accessory: .menu / .date / .toggle / .stepper / .textField / …)
        │   }                                dividers under the rows' text (no Divider())
        └── FormSection(…) { … }
```

Entity heroes type on the system keyboard: they are forms, not calculators.

### Action sheet (rate change, pay all)

`LoanRateChangeView`, `DepositRateChangeView`, `LoanPayAllView`. The same container and cards
without a hero: `EditSheetContainer(wrapInForm: false)` → `ScrollView` → a `FormSection` with the
fields, then a conditional impact `FormSection`. **Tenra has no system `Form` sheets left:**
`wrapInForm: true` is unused, and a new sheet is built from cards.

### Money entry (calculator)

`TransactionAddModal`, `TransactionEditView`, `AccountActionView`, `LoanPaymentView`,
`LoanEarlyRepaymentView`: a `ScrollView` with `HeroSection`, `AmountInputView(calculatorModel:)`,
the source and category selectors under `SectionHeader`s and `FormSection`s for the rest, with the
`CalculatorKeypad` in `.safeAreaInset(edge: .bottom)`. The categories are chips with their icon in
their colour in a row that scrolls sideways, as the subcategory chips under them
(`CategorySelectorView`: `UniversalFilterButton`s in a `UniversalCarousel(config: .filter)`, the
chosen one scrolled into view when the form opens or picks another, never the chip just tapped:
centring it moved the row under the finger). Rules in §5. Money towards a goal or back
on a debt (only a note and a date) is `MoneyEntrySheet`, an adapter over DesignKit's
`AmountEntrySheet` (4.14.0), the same layout ready-made.

### Entity detail

`AccountDetailView`, `CategoryDetailView`, `SubscriptionDetailView`, `DepositDetailView`,
`LoanDetailView`, `GoalDetailView`, `DebtDetailView`, `AssetDetailView`, all through `EntityDetailScaffold`:

```
ScrollView
└── VStack(spacing: AppSpacing.lg)
    ├── hero (HeroSection; an account's is its card, `AccountWalletCard`)  .screenPadding().scrollHero()
    ├── actions bar                up to three DSButtons (an account: record, transfer, top up)
    ├── info rows card             UniversalRow(config: .info) + InfoRowLayout rows in a FormSection
    ├── custom sections            the screen's own cards (FormSection for a list of rows)
    └── GroupedTransactionList     day headers SectionHeader (default style), TransactionCard rows
+ .heroAccentGlow(icon:tint:) on the screen; the title and amount appear in the nav bar once the
  hero scrolls out; the toolbar menu (edit, delete, …)
```

- A hero with a progress passes a word as `ProgressConfig.label` ("Paid off", "Saved",
  "Returned"): `HeroSection` draws "label · NN%" itself.
- **One rhythm for every list of rows (DesignKit 8.6.0, the owner's call after the row audit of
  2026-11-03):** each row pads itself 12 pt above and below (`.standard` and `.info` alike,
  `TransactionRow`, `ScheduleRow`, `ItemRow`, a custom row's `.padding(.vertical, AppSpacing.md)`),
  a divider under each row's text (`RowDivider`), a section's header 12 pt above its card. A list
  of rows in a card is a `FormSection` (it draws the dividers); a card stacked by hand is
  `VStack(spacing: 0)` with a `RowDivider` between rows, padded only at the sides
  (`.padding(.horizontal, AppSpacing.lg)`), so the rows' 12 pt are its edges too. Never rows in
  a spaced stack without dividers. The loan's Statistics and Schedule, the deposit's interest
  card (its accrual a row of its own), the Insights detail lists, the category deep dive's
  subcategories, Ten's cards and recent chats and the CSV import result are `FormSection`s; a
  card's title is the section's header above it, not a line inside it (the loan's breakdown
  too).
- A goal's contributions and a debt's repayments (no transactions behind them) are a custom
  section: `SectionHeader` 12 pt over a card of `HistoryEntryRow`s (DesignKit's `AmountRow`, info
  style: the note as the title, the date under it) padded `AppSpacing.lg` at the sides only, the
  rows' own 12 pt at its edges, dividers inset past the row's icon, a deleted entry dissolving
  (§7).

### Actions: names, menus, confirmations

One name per action across the app (the action audit of 2026-11-08: "Изменить" on accounts and
"Редактировать" on deposits came from copies of one key).

- **One key per common action**: `button.edit`, `button.delete`, `button.cancel`, `button.ok`,
  `button.save`, `bulk.selectAll` / `bulk.deselectAll` (DesignKit's list toolbar reads the same
  two). No per-screen copies (`deposit.edit`, `common.delete`, `quickAdd.cancel`, `voice.ok` were
  folded into these): a copy drifts in some locale.
- **A menu names the verb only**: a context menu and a detail screen's toolbar menu say "Edit" and
  "Delete", never "Edit loan"; the entity's name goes in the sheet's title and the confirmation.
- **Order of a menu**: Ask Ten (where the screen has it), Edit, the entity's own actions (change
  rate, link payments, estimate, pause or resume, …), a divider, Delete (destructive, last).
  `TransactionCard`: Edit, Stop recurring or Resume, a divider, Delete. Symbols: `pencil`,
  `trash`, `link.badge.plus` (link payments), `pause.circle`, `play.circle`, `stop.circle`.
- **Sheet titles**: "New X" (`modal.newAccount`, `deposit.new`, `goal.new`, …) to create, "Edit X"
  to change. A list's add button (`cardListToolbar(addLabel:)`) and its empty state's button use
  the same "New X" key; the empty state's text says what the list is for, not "start adding
  transactions".
- **Delete confirmations are `.alert`s** (not `.confirmationDialog`): title "Delete X?", a message
  saying what happens, Cancel, then the destructive button. Where transactions stand behind the
  entity it offers "Delete X only" and "Delete X and transactions" (accounts, categories,
  subscriptions; a loan's "and payments"), the same from its list and from its own screen; a
  selection of several uses the `bulk.delete*` keys.
- The words per language (ru "Изменить", pt-BR "Excluir", sentence case in en): [localization.md](localization.md)
  §Action words.

### Lists

Every list of things the person keeps is DesignKit's `CardList` with `.cardListToolbar` (8.0.0):
one set of actions on all of them, and no swipes (the design lint fails on `.swipeActions`). A tap opens an item, a long press shows Edit and Delete (with
a confirmation), the toolbar selects several to delete ("Delete N" under the list), reorders by
dragging and adds; no swipe actions.

- **Accounts** (`AccountsManagementView`): a `CardStack` of `AccountWalletCard`s while browsing,
  the list below while selecting or reordering ([domains/accounts.md](domains/accounts.md)).
- **A card per item** (`AccountsManagementView`, `DepositsListView`, `CategoriesManagementView`):
  `CardList(.cards)` of `AccountRow` / `CategoryRow` (DesignKit's `AmountRow` in the list style)
  padded in a glass card each; `CardListSkeleton` while the balances load. The order is
  `Account.order` (accounts and deposits apart) and `CustomCategory.order`.
- **Ready-made cards** (`LoansListView`, `GoalsListView`, `DebtsListView`,
  `SubscriptionsListView`): `CardList(.stack)` of `LoanCard` / `GoalCard` / `DebtCard` /
  `SubscriptionCard` (DesignKit's `PayoffProgressCard` and `RecurringPaymentCard`) in
  `NavigationLink`s; the circle and the handle sit beside the card. The order is `Account.order`
  (loans: only while the filter shows every loan), `SavingsGoal.order` (within in progress or
  reached), `PersonalDebt.order` and `RecurringSeries.order` (CoreData v16; nil keeps the list's
  own order, the soonest due first for debts). ⚠️ A list in `CardList` must be built from that
  stored order and apply each `onMove` at once: CardList calls it on every item the finger
  crosses, with indices of the last render. `LoansViewModel.loans` once filtered the accounts
  without sorting, so a drag saved the order and the list drew the old one again; goals, debts
  and assets move through their store's synchronous `move(_:)` (saved after), not a
  `Task { await reorder }` a turn later. **A tap anywhere opens an item** (the owner's check of
  build 65): the `.cards` lists (accounts, deposits, categories) pass `onOpen:` (DesignKit
  8.5.0) and their rows (`AccountRow`, `CategoryRow`, `onEdit: nil`) have no button of their
  own, so the card's padding opens it too; a row of Tenra's own in a button puts
  `.contentShape(Rectangle())` inside the label (`MerchantChoiceRow`, the Wallet merchants,
  the Support ID row), never after `.buttonStyle`, where it widens nothing. Goals and debts show three
  `PayoffProgressCardSkeleton`s until their store loads, replaced through `.skeletonReveal` (§7).
- **Assets** (`AssetsListView`): a hero on `.heroBackground` with the total, its gain and its
  worth over time (`HeroSparkline`), the screen's title inline, `.heroScrollEdge()` on the scroll
  view; under it `CardList(.stack)` sections of `AssetCard` (DesignKit's `HoldingCard`, 8.2.0)
  rising over the colour's end (`.padding(.top, -AppSpacing.xxl)`). Order: `Asset.order` within
  a section, the sold ones by sale day. Three `HoldingCardSkeleton`s until the store loads.
- **Subcategories** (`SubcategoriesManagementView`): `CardList(.section)`, every subcategory a
  row of one glass card (`SubcategoryManagementRow`, `ItemRow(style: .large, titleFont:
  AppTypography.h4)` with its usage in a `MetaLine`, which pads itself in the section since
  DesignKit 8.1.0), in the chosen sort (name, last used, usage) from the
  sort menu; no dragging (`canReorder: false`). A tap edits the name.

### History

`HistoryTransactionsList` (DesignKit 8.0.0): a `ScrollView` of a `LazyVStack` of day cards, each
one glass card with the day and its total (`SectionHeader(day) { day total }`) on top and its
`TransactionCard(…).equatable()` rows under it, a `RowDivider` under each row's text (past the
44 pt icon). The card is padded at the sides; 12 pt above the day, then the rows' own 12 pt
(`TransactionRow`, DesignKit 8.6.0) under it and at the bottom. Entity detail screens and link payments show their days the same way
(`GroupedTransactionList`). `TransactionCard` adds the edit sheet (a plain sheet, no zoom from the row: a zoomed form
shrank and followed the finger on small drags, App Store review of 19 Dec 2026) and the context menu (Edit,
the recurring series' Stop recurring or Resume, Delete; no swipe actions) to `TransactionCardView`, which
maps the transaction onto DesignKit's `TransactionRow`. Sections are sliced with an
infinite-scroll trigger (`LoadMoreFooter`), so a long history renders a bounded number of days
(CLAUDE.md rule #4). Per-row data (style, accounts) is resolved at the `ForEach` (§6).

### Settings

A page of Home's stack (the gear pushes `HomeDestination.settings`; not a sheet), titled inline:
`SettingsProHero` on top, full width, then a `ScrollView` of glass sections
(`FormSection(header:)`, bold in sentence case since DesignKit 8.0.0, which removed `.compact`;
with a `footer:` of plain `Text` when it has one) with `UniversalRow(config: .settings)` rows:
`accessory: .navigation {}`, `.action {}` (with `role: .destructive` for a destructive one),
`.toggle($value)` or `.picker`, `.menu` (DesignKit 7.0.0: one row with an accessory instead of
the twelve rows before). The list insets the rows, so `.settings` has no horizontal padding of
its own. A form card's rows keep the default `config: .standard`: 12 pt above and below
(DesignKit 8.6.0; 16 in 8.0.0), and the `FormSection` card pads them at the sides, its header
12 pt above it.

The sections go from the app as a whole to its features, then the data, then what can't be
undone: the Tenra Pro hero, General (base currency, formats, background, voice language), insight
alerts, Privacy, Assistant, Siri & Shortcuts (the Wallet automation guide), Wallet (To review,
merchants, cards, the merchant logos switch), Backups, Export and import, Danger zone, restore
and redeem (free users), About.

- **Tenra Pro** (`SettingsProHero`): a `HeroSection` (crown, "Tenra Pro", the status `Badge` with
  `.holographic()`, the plan and renewal date or the pitch) on DesignKit's drifting
  `AuroraBackground`, which is the hero's own background (it scrolls with the page, reaches up
  under the navigation bar and over a pull-down, and fades out by the hero's bottom, so no glass
  section sits on the drift), and one full-width `DSButton`: "Get Tenra Pro" with the shine
  sweeping across it once, opening the paywall (RevenueCat's: what Pro includes is listed there,
  not here), or "Manage Subscription" for a subscriber; none for a Founding User. While the App Store cannot
  charge for the renewal (`ProStatus.billingIssue`) the badge says "Payment failed", the subtitle
  until when Pro stays, and "Check the card" (the Apple Account's payment method) stands above
  "Manage Subscription"; Home shows the same as `BillingIssueCard`. The paywall
  hangs on the hero, not on the button: buying removes it. Restore purchases and redeem a code
  (StoreKit's offer-code sheet) are `SettingsPurchaseSection`, above About, for free users.
- **Wallet automation guide** (`WalletSetupGuideView`): a paged `TabView`, one step per page, the
  Next `DSButton` in a `safeAreaBar`; each page a picture (`WalletSetupIllustration`: the
  Shortcuts screen as a schema of `AppColors.Background` cards, grey bars for what the step does
  not name, the thing to tap on a pale accent with `selectionOutline`, decorative for VoiceOver),
  "Step N of M" in the accent, an `h3` title and `ArticleBody`. A screenshot in the asset catalog
  replaces a picture (docs/domains/intents.md §6.1).
- **A choice from a list**: the voice language is `UniversalRow(config: .settings, accessory:
  .picker(…))` (the chosen value in `bodySmall` secondary, pushing a `List` of checkmark rows
  with system search when long; `NavigationPickerRow(style: .list)` before DesignKit 7.0.0); the base currency is a `NavigationLink` with
  the same row, pushing `CurrencyPickerView`.
- **Formats** (`FormatsSettingsView`, docs/archive/plans/plan-formats.md §3.2): a preview `FormSection` (a
  day by `DateFormatters.day`, three `TransactionRow`s in the onboarding's categories, the week
  from its first day as `Badge`s, that day filled; rebuilt on `FormatSettings.version`, shown
  while Home's eye hides amounts), then Dates and Amounts: `UniversalRow(title, value: <short
  name>, accessory: .navigation)` rows whose values are compact samples that fit the half of
  the row DesignKit gives a value at 375 pt in all 12 languages (today with a short month and
  no year in words, "Nov 3", with the year in the numeric styles; the day; "1 234,56"; the
  sample amount "1 234 ₸"; "If any") opening `FormatOptionsPage`, a `FormSection` of checkmark rows whose title
  is the option's sample and whose hint says what it means ("Space and comma", "1 234 and
  1 234,50"), with the choice's footer; a tap chooses and goes back. Not DesignKit's `.picker`:
  one label per option did not fit the row and lost the descriptions. Samples are built with
  `DesignKitBridge.amountConfiguration` before an option is chosen; the footer names the
  region; "Use the region's format" is a secondary `DSButton`, only while `isCustomized`. A
  change rebuilds each tab's root inside its `NavigationStack` (`.id(formatSettings.version)`,
  TabViews; not Voice and Import), never the stack, and the roots open their pages through
  value links registered outside the rebuilt part, so the open pages stay. On Settings itself
  the Pro hero (renewal date) and Backups (size, `NumberDisplay.fileSize`) rebuild on the
  version.
- **Assistant** (`SettingsAssistantSection`): the cloud and "Ten chats" toggles and "What Ten
  knows about me" (`AssistantMemoryView`: a glass `FormSection` of `ItemRow(style: .large)`
  without a chevron, since a row opens an editor sheet, and a long press edits or forgets;
  `ItemRowSkeleton(style: .large)` rows while loading; rows and skeletons pad themselves in the
  section since DesignKit 8.1.0).

- **Backups** (`BackupRowView`): `ItemRow(style: .large)` with the date, the "Auto" badge, a
  `MetaLine` of counts and size, and the restore arrow as its accessory, in a glass
  `FormSection` where it pads itself (DesignKit 8.1.0); a tap restores, a long press shows Restore and
  Delete.
- **Quick-access currencies** (`QuickAccessCurrencyPickerView`): DesignKit's `CurrencyRow`, the
  row `CurrencyList` draws; an account's currency with `isLocked: true` (grey check), the others
  in a plain `Button` with `.contentShape(Rectangle())`.

### Tabs

- **Home** (`ContentView`): `ScrollView` → `VStack(spacing: AppSpacing.lg)`: `AccountsCarousel`
  (`AccountCard` = `BalanceCard(isLive: true)`) or `EmptyCard`; `TransactionsSummaryCard` in a
  `NavigationLink` to History (`.buttonStyle(.bounce)`); "Ten writes"
  (`AssistantNoticesSection`: the newest unread notice under a `SectionHeader`, fading in and out
  with the animation outside its conditional); the category grid
  (`TransactionCategoryPickerView`). Background by the user's choice: none, the spending gradient
  (`CategoryGradientBackground`, still) or a wallpaper.
- **Finances** (`FinancesView`): `ScrollView` of `FinanceCard` summaries (accounts, deposits,
  assets, upcoming payments while something is due, subscriptions, loans, goals, debts, categories, subcategories), each with its figure in
  `RedactableAmount` (hidden with the other amounts, a skeleton while loading) and
  `PackedCircleIcons(style: .shelf)` (§7). The Debts card shows two totals (owed to the person,
  owed by them) and its open debts on the shelf, green and red by direction.
- **Analytics** (`InsightsView`): sections through `InsightsSectionView`
  (`SectionHeader(title, systemImage:, style: .large)`); detail screens put
  `SectionHeader(style: .large)` over their charts.
- **Filter sheets** (`AccountFilterView`, `CategoryFilterView`, `TimeFilterView`):
  `SectionHeader(title)` (default style) over selectable rows; History opens them at half height,
  pulling up to full (`[.medium, .large]`). An account's or a category's icon in a list row is a
  44 pt tile (`AppIconSize.Tile.sm`) on its plate, as in the accounts, deposits and categories
  lists (`AmountRow(style: .list)`): the filters, a link payment's subcategories, Wallet merchants.

### Search

System search only (CLAUDE.md): `.searchable` places the field (History: the bottom bar,
`DefaultToolbarItem(kind: .search)`, `.searchToolbarBehavior(.minimize)`), and DesignKit's `.dsSearchSuggestions` (3.5.0) puts the
recent queries and suggestions in the system's own suggestion list. Each screen keeps its
`RecentSearches` with `@AppStorage` under its own key:

| Screen | Recent queries key | Suggestions |
|---|---|---|
| History (`HistorySearchSuggestions`) | `history.recentSearches` | the user's categories and subcategories (the search matches them by name; accounts are left out, the text search does not match them) |
| `LinkPaymentsView` | `linkPayments.recentSearches` | none |

If a system variant misbehaves, pick another system variant or restructure the screen; the precedent
is History ([gotchas.md](gotchas.md) §SwiftUI Layout, the `.searchable` drawer).

The suggestions cover the screen while the field is focused and something matches; a tap fills
the field and hides them until the text changes, so the live list shows again. The subcategory
picker is DesignKit's `SearchablePicker` (§4), whose search keeps no recent queries.

### Empty, loading, error

- Loading: the component's `<Name>Skeleton` in its place, not a `ProgressView()`.
- Empty: `EmptyState` (`.standard` on a screen, `.compact` in a card, `.error` for a failure).
- A card that switches between empty and loaded animates the switch:

```swift
if items.isEmpty {
    EmptyState(…).transition(.opacity)
} else {
    loadedContent.transition(.opacity)
}
// outside the conditional
.animation(AppAnimation.gentleSpring, value: items.isEmpty)
```

---

## 5. Amounts

### Hard rule

**A money value never reaches the user without a canonical formatter** (CLAUDE.md rule #7). No
exceptions for temporary code, debug screens or committed previews. Every type below is
DesignKit's (`DesignSupport`, `DesignComponents`) except `AmountInputView`; the internals, the
overflow policy and the formatter cache are in DesignKit's design-system.md §6 and §12.

### What to use

```
Rendering a money amount?
├── Standalone view (card, header, a row's trailing amount, chart label)
│   └── FormattedAmountText(amount:currency:prefix:fontSize:fontWeight:color:)
├── Label-value row in a detail screen
│   ├── One amount → UniversalRow(label, config: .info, accessory: .amount(…, currency:, prefix:)) / InfoRowConfig(… amount:, currency:)
│   └── Composite ("X / Y (Z%)", "spent / budget", "+A · −B")
│       → InfoRowConfig(… value: "<VoiceOver text>", valueContent: AnyView(
│             HStack { FormattedAmountText(…); Text("/"); FormattedAmountText(…) }))
│         never Text("\(spent) / \(total)"): the amounts lose smart decimals and the dimmed .XX
├── A String is needed (HeroSection.subtitle, a sentence, accessibilityLabel)
│   └── Formatting.formatCurrencySmart(amount, currency:)
├── The user types an amount
│   └── AmountInputView (Tenra) over CurrencyAmountInput / AmountInput; never bypass
│       AmountInputFormatting
├── Compact chart axis label
│   └── ChartValueFormat.compactString(amount)
├── Storage, CSV, search key, persistence
│   └── AmountFormatter.format(_:) / .parse(_:)
└── A NumberFormatter in a List / ForEach
    └── AmountDisplayConfiguration.formatter (cached; never .makeNumberFormatter())
```

### Formats

Dates and numbers follow the phone's region (1 234,56 ₸ and "3 ноября" in Kazakhstan, 1,234.56
and "November 3" in the US) until the person picks their own in Settings › Formats
(`FormatsSettingsView`): the date style, the first day of the week, the separators, the currency
symbol's place and cents. Each item follows the region until it is chosen. Free.

- **`FormatSettings`** (`Services/Settings/`, MainActor, owned by `AppCoordinator`, in the
  environment): the choices (`FormatChoices`, App Group defaults, key `settings.formats`, so the
  widget reads them) resolved against the region (`FormatPreferences.resolve` → `ResolvedFormats`).
  `FormatSettings.snapshot` is the thread-safe copy for code off the main actor or running before
  the coordinator exists (`InsightsService`, `TimeFilter`, the widget snapshot, intents).
  `version` grows on each change; `onChange` calls `AppCoordinator.formatsDidChange`.
- **`DesignKitBridge.apply(_:)`** carries the resolved formats into DesignKit:
  `AmountDisplayConfiguration.shared` (separators, the secondary grouping of 1,23,456, the
  symbol's place, cents) and the `DesignKitDateFormat.day` hook (`MonthCalendar`,
  `DateRangePickerSheet`). `configure()` calls it at launch, `formatsDidChange` on each change.
  DesignKit's own default is "." and " " in every language. It sets `separatorsOverrideLocale`,
  so amounts group by 3 from 1 000 on whatever the device's locale (DesignKit 8.8.1: es_ES and
  it_IT would leave "1234,56" ungrouped, en_IN would group by lakh unasked), as `NumberDisplay`
  does. A symbol before the number touches it when it is a sign ("₸1 234", "$1,234") and keeps a
  no-break space when it has a letter ("R$ 1.234,56", "CHF 1’234.50"); the widget's
  `WidgetData.money` mirrors both rules. `shared` is safe to write on the main actor while an
  insights pass formats off it.
- **`NumberDisplay`** (`Utils/`): every number that is not money (percentages, rates, areas,
  months, file sizes) with the chosen separators.
- **`DateFormatters.day(_:includeYear:abbreviated:style:locale:)`**: every day date in the chosen
  style (§6).
- **`AppCalendar.current`** (`Utils/`): the calendar of every week and month boundary, with the
  chosen first weekday: "This week", weekly budgets, Analytics' weeks, the digest's day, Siri's
  "this week". MainTabView sets it as `\.calendar`, so system `DatePicker`s and DesignKit's
  calendars start the week on the same day.

**Display numbers and day dates only through these**: money through `FormattedAmountText` /
`formatCurrencySmart` (above), other numbers through `NumberDisplay`, day dates through
`DateFormatters.day`, week boundaries through `AppCalendar`. Not `String(format: "%.1f%%")`,
`.formatted(.percent)`, a `DateFormatter` with a fixed `d MMMM` for display, or `Calendar.current`
for a week. Stored amounts, CSV, the numbers in Ten's context and parsing typed amounts keep their
fixed format (`AmountFormatter`); stored dates keep `yyyy-MM-dd` (`FastDateParser`, POSIX).

**A change applies without a relaunch** (CLAUDE.md rule 12). Text written ahead of time is
written again by `AppCoordinator.rebuildFormattedText`: an insights pass whether Analytics shows or
not (it reschedules the weekly digest and rewrites the pending signals), Ten's kept messages
(`AssistantInbox.rewriteTexts`: each from its own values; one without values keeps its words,
[domains/assistant.md](domains/assistant.md) §6), the
subscription reminders and the widget snapshot. The tab roots rebuild on `formatSettings.version`
(`.id`; not Voice and Import, whose state is in flight). A cache of formatted text keys on the
formats: history's section labels (the date style), Analytics' category pages
(`CategoryDeepDiveKey.formats`). A new cache of formatted text does the same, or is rebuilt in
`rebuildFormattedText`.

### Hidden amounts

The eye on Home sets `\.amountsHidden`. `FormattedAmountText`, `RedactableAmount` and the rows
built on them (`AmountRow`, `UniversalRow`'s `.amount` accessory) hide themselves. A `String` the app builds with an amount
uses `amountsHidden ? Formatting.hiddenAmount(currency:) : Formatting.formatCurrencySmart(…)`
(a hero subtitle, a forecast line, a money sheet's "left" line). An insight whose subtitle carries
an amount also sets `Insight.hiddenSubtitle`, and views show `insight.subtitle(amountsHidden:)`.

### Overflow

`FormattedAmountText` handles a narrow container itself (`AmountDisplayPolicy.adaptive`, the
default): the full number, then "1,2 млн ₸", then "1 млн ₸". A value that fits always renders in
full, and VoiceOver always reads the full amount. Never pre-shorten with
`Formatting.formatCurrencyCompact` at the call site. `.full` is for amount editors and the
calculator display, `.compact` for very tight chrome.

### Sign and prefix

- Negative is automatic: `-1 200 ₸` for a negative `Double`.
- Positive needs `prefix: "+"`: `prefix: diff > 0 ? "+" : ""` on `FormattedAmountText` or the `.amount` accessory.
- Income and expense in transaction lists: `TransactionDisplayHelper.amountPrefix(for:)` and
  `.amountColor(for:)` (§6), passed to `FormattedAmountText`.

### Forbidden (flagged in review)

| Pattern | Why | Use |
|---|---|---|
| `Text("\(amount) \(currency)")` | no grouping, no symbol, no smart decimals | `FormattedAmountText` |
| `Text(String(format: "%.2f", amount))` | no currency, ignores the locale | `FormattedAmountText` / `formatCurrencySmart` |
| `String(format: "%@%@", "+", Formatting.formatCurrency(…))` | hand-built sign | `prefix: "+"` |
| `NumberFormatter()` in `body` / `List` / `ForEach` | an allocation per frame | `AmountDisplayConfiguration.formatter` |
| `Formatting.formatCurrency(…)` for display | always shows `.00` ("14 924 515.00 ₸") | `formatCurrencySmart` / `FormattedAmountText`; `formatCurrency` is for VoiceOver and storage |
| A `Decimal` in string interpolation | no symbol, no grouping | `NSDecimalNumber(decimal:).doubleValue` into a formatter |

### Calculator input

`AmountInputView(calculatorModel:)` swaps the system keyboard for DesignKit's `CalculatorKeypad`
over `CalculatorInputModel` (its `ExpressionEvaluator`: `+ − × ÷` on `Decimal`, no `=`, a live
result). Used in `TransactionAddModal`, `TransactionEditView`, `AccountActionView`,
`LoanPaymentView`, `LoanEarlyRepaymentView`.

- `currencyPlacement: .trailing` in a transfer, a top-up, a new entry and an entry being edited (the
  owner's choice, 2026-12-29): the digits in the middle of the screen, the currency after them, a long
  amount smaller. The other forms (voice, debts, loan payments) keep the currency under the amount.
- The host owns `@State CalculatorInputModel`, puts `CalculatorKeypad` in
  `.safeAreaInset(edge: .bottom)` and mirrors `calc.amountText` into its form's amount with
  `.onChange` (validation, save and conversion keep reading that binding).
- Pre-fill with `CalculatorInputModel(seed:)` at init, or `.seed(_:)` in `onAppear` for a default
  computed late.
- ⚠️ **A sheet with the keypad and an inline `FormTextField` (the note) coordinates focus, or two
  keyboards stack.** The host keeps `@FocusState descriptionFocused`, passes
  `externalFocus: $descriptionFocused` to the field, shows the keypad only
  `if !descriptionFocused`, and sets it to `false` from `AmountInputView(onCalculatorTap:)`.

### The keyboard

A tap off a text field hides the keyboard on every screen and sheet (`KeyboardDismissal`,
`Utils/`, installed on each window by `AppDelegate`): one window tap recognizer that never takes
the tap from the view under it. It leaves the keyboard up when the tap lands in a text field or
text view, when it moves the focus to another field (it decides 0.1 s later, after the tapped
view's own action), and in a zone marked `.keepsKeyboardOnTap()`: `AmountInputView` (its amount
is a button over a hidden field) and Ten's composer (`AssistantComposerBar`: send, attach, the
microphone). A new control that focuses a field itself, or sends what a field holds, gets the
modifier. Nothing to add per screen otherwise; `scrollDismissesKeyboard` stays where a list
scrolls under a field.

---

## 6. Dates, categories, transaction colours

These helpers are Tenra's (`Tenra/Utils`): they read Tenra models.

**Dates** (`DateFormatters`, cached, `nonisolated`):

| Member | Format | For |
|---|---|---|
| `dateFormatter` | `yyyy-MM-dd` | storage, parsing |
| `day(_:includeYear:abbreviated:style:locale:)` | the chosen date style: words (the locale's own `dMMMM` / `dMMM`, `d MMMM yyyy` where the locale's is plain `d MMMM`), `dd.MM`, `MM/dd`, ISO (always with the year) | every day date; `abbreviated` keeps compact labels short |
| `displayDateOmittingCurrentYear(_:)` | the year only outside the current one | next-charge dates and the like |
| `displayString(from:)` | ISO string → a day date, no year | a stored date string |
| `timeFormatter` | `HH:mm` | time |

**Category style.** Resolve it at the `ForEach`, not inside the row:

```swift
let styleData = CategoryStyleHelper.cached(
    category: tx.category,
    type: tx.type,
    customCategories: customCategories
)
// pass styleData (an Equatable struct) to TransactionCard
```

`CategoryStyleCache.shared` holds the results; a category edit drops its entry with
`invalidateCategory(_:type:)`. Category colours in DesignKit components come through
`AppColors.Data.color(for:opacity:customCategories:)` (§2).

**Transaction amount colour and sign.** `TransactionDisplayHelper.amountColor(for:)` and
`.amountPrefix(for:)`; the deposit-aware overloads take `targetAccountId`, `depositAccountId` and
`isPlanned`. Future-dated rows dim through `displayOpacity(for:)`.

---

## 7. Motion and effects

The rules are DesignKit's ([motion.md](https://github.com/DKLapps/DesignKit/blob/main/docs/motion.md)):

- Animations come from `AppAnimation`: `.snappy` answers a touch, `.smooth` is content that
  changes. No bare `withAnimation {}`, `.easeInOut(duration:)` or inline `.spring(…)`.
- Movement goes through the Reduce Motion aware tokens or
  `@Environment(\.accessibilityReduceMotion)`; opacity-only fades stay under Reduce Motion.
- A `TimelineView` decoration that never ends goes behind `AmbientMotionGate` and draws a still
  frame when the gate is closed.

Where each DesignKit effect is used in Tenra, so a new screen reuses the pattern:

| Where | Effect | Rule |
|---|---|---|
| Home background | `AuroraBackground` by spending (`CategoryGradientBackground`) | **still**: a moving background under Liquid Glass redraws every glass card each frame |
| Accounts carousel | `BalanceCard(isLive: true)` | rolls up once per card identity; flashes the direction of a change |
| Financial health hero | `ScoreGaugeCard(decodesScore: true, style: .hero, showsMaximum: true)` (DesignKit 4.2.0: edge to edge, a gauge wider than the screen, on a gradient of the grade colour; the weighting card rises over its end), with a trend in points against the score at the end of last month (4.3.0, `FinancialHealthScore.previousScore`) | not on the feed's `HealthScoreCardView`: a lazy feed would replay it on scroll |
| Savings rate detail | `SavingsRateHeroCard` over `ScoreGaugeCard(value:unit: "%", style: .hero)` (4.3.0): the rate on 0–40% with the 10% and 20% marks, its band, the saved amount; in place of the header and the hero gauge, the formula card rises over its end; `entranceDelay` waits for the zoom into the detail | the insight's feed card keeps its mini gauge |
| Insight details | DesignKit 4.5.0: the header (`HeroSection` with its trend) and the hero visual on `.heroBackground(insight.severity.color)` (only with a hero visual and never on a screen with an `OrbChart`, the owner's rules of 2026-10: a header alone, as cash flow, income growth, the daily average, wealth change and the budget lists have, stays on the page, as do the category and account orbs; `InsightDetailView.showsHeroColour`), edge to edge from the screen's top edge (`.heroScrollEdge()` on the scroll view; 4.5.1); in dark mode a deep gradient with the pieces in white, in light mode a pale tint with black text (4.5.1); the chart and detail cards rise over the gradient's end. A long amount shrinks inside the gauge's arc (4.5.1). Large expense: `LargeTransactionHeroCard` over `ScoreGaugeCard(amount:…norm:)`, the expense against the usual one ("13,9× the usual"). Budget headroom: `BudgetHeadroomHeroCard`, what is left of the budgets ("left of 380 000 ₸") | the colour is the insight's tone; the paged category breakdown keeps its own layout |
| Entity detail | `.scrollHero()` on the hero (from `EntityDetailScaffold`), `.heroAccentGlow` on the screen | every detail screen but an account's, whose card has the logo's colour itself; the glow's colour comes from the hero icon |
| Voice screen | `EdgeGlow`, `VoiceWave(style: .orb)` stop button, `.thinkingShimmer`, `StreamingText`, `.cascadeIn`, `.borderBeam` on the live card, a one-time `.spotlight` | [domains/voice.md](domains/voice.md) |
| Loan detail | `.celebration` on the false → true edge of `isPaidOffLoan`, with the banner and the haptic | the moment only, never the state |
| Assets | the list's hero on `.heroBackground(Color.income)` while the assets gained (the accent otherwise) with `HeroSparkline` of their worth over time; `HoldingCard(isLive: true)` rolling the values up and `.scrollReveal()` on each card; on an asset's screen `HeroSparkline` of its valuations under the hero, `.sparkleBurst` for a valuation above the value, `.celebration(playsHaptic: false)` for a sale above the purchase price | a still background under the glass, as Home's; the charts wait for the push (`entranceDelay` 0.3 s) |
| Goal reached, debt settled | `.celebration(trigger:, playsHaptic: false)` when a contribution, an edit or the account's balance reaches the target, or a repayment covers the rest | the money sheet has already played the success haptic |
| Detail histories (`GroupedTransactionList`, a goal's contributions, a debt's repayments), voice cards | `.dissolve` removal, opacity insertion | for deleting something the person owned, not every disappearance |
| One-time hints | `.spotlight` + `FeatureTourState` | points at content the person can see, not at system chrome (tab bar, toolbar) |
| Settings, Tenra Pro | `.shine` once each time the purchase row appears; `.holographic()` on the Active / Founder badge | foil only on the badge, so the row's taps stay the row's |
| Toasts (`MessageBanner` over a screen), selection checkmarks in edit mode | `.transition(.popIn)` | edge-attached bars keep `.move(edge: .bottom)` |
| A list replacing its skeleton (accounts, deposits, link payments, goals, debts, what Ten knows) | content `.transition(.skeletonReveal)`, skeleton `.transition(.opacity)`, `.animation(AppAnimation.smooth, value: <is loading>)` on the container | the Insights feed shows its skeleton until it is computed once (`InsightsViewModel.hasComputed`) and comes in through `.skeletonReveal`; later recomputes keep it, each section fading with `ContentRevealModifier` |
| Finances cards | `PackedCircleIcons(style: .shelf)` (DesignKit 4.4.0): app icons in a row in a pocket, a light running across them; `FinanceCard` centres them in the card (4.5.0); 36 pt tiles in every card, the largest that fit and a "+N" for the rest, the row at the card's trailing edge (4.5.1) | no `.orbit` |
| Assistant | `ParticleCreature` (a drop of glass since DesignKit 9.18.0, `DesignKitTheme.creature`; what follows about particles and light describes the sphere before it, the moods, words and gestures are the same): interactive hero on the assistant's home (`AssistantView`), `.compact` at 52 pt in a 64 pt glass circle with a glass status capsule in the middle of a chat's navigation bar (`AssistantChatView`, a page pushed per chat: back and Ten only, no tab bar), hanging a little below the bar in a `safeAreaBar(edge: .top)`, over the system's soft scroll edge effect (`.scrollEdgeEffectStyle(.soft, for: .top)` on the thread: no line under the bar, the owner's call 2026-12-11); the chat is pushed, not presented with `.fullScreenCover` from a scroll view, where the system draws no edge effect; `.compact` on the "Ten writes" cards (`AssistantNoticeCard` over DesignKit's `NoticeCard`, 4.14.0), which live on Home (`AssistantNoticesSection`), not in the chat; the action tab is `CreatureTabLabel` (4.8.0, the still `CreatureGlyph`) and the assistant's home is that tab's page, its latest chats `ItemRow`s with a delete context menu, the field `MessageComposer(leading:onVoice:)` (almost opaque while focused, 4.9.0) with a paperclip `MessageComposerAccessory` and the microphone; questions in `MessageBubble`, a day line (`ConversationDivider`) over the first question of each day once a thread is not all from today, reply text in grey `MessageBubble(markdown:)` bubbles, the cards under them (streamed as it is written), the turn's steps in a live `ActionLog`, recent chats as `ItemRow`s in a card, presets in `SuggestionChips(layout: .wrap)` on the home, a reply's follow-ups as one edge-to-edge `.scroll` row pinned over a chat's field (`AssistantComposerBar`), reply blocks with `.cascadeIn`, a chart block's categories as `CategoryBreakdownRow`s (a `MiniDonut` above when asked) and its periods as DesignKit's `BarChart` (`LineChart` when asked), three dots (`TypingIndicator`) until the first step; the voice sheet reuses the voice screen's `EdgeGlow`, stop orb (`VoiceStopOrb` over DesignKit's `VoiceOrbButton`, 4.14.0) and `StreamingText`; attachment, confirm and list cards are `AssistantCard` (the look of DesignKit's `FormSection(style: .glass)`, which 8.0.0 folded into the one section with dividers: a `cardStyle()` card that pads and spaces its pieces, under an optional `SectionHeader`) with `UniversalRow(accessory: .info / .amount)`, `InlineStatusText` and a full-width `DSButton`; "Ask Ten" on other screens shows `CreatureGlyph.templateImage(size:)` | the mascot's mood follows the screen (thinking while it works, the reply's mood after, confused or sad on a failure); one still frame under Reduce Motion; since 4.7.0 it has no glass: the particles, a thin lit rim and a soft halo, drawn in coloured ink on a light page and glowing on a dark one, over a soft blurred shadow; since 4.9.1 a soft core of the mood's colours fills the sphere (its body on a light page, a fainter glow on a dark one), breathing with it and flaring at a tap; since 4.10.0 it speaks in words of light and gestures (`AssistantChatter` over `speech:` and `.creatureGesture`): a glad greeting with a wave once a day on the home (a whisper late at night), a hint pointing down at the presets while there are no chats, a nod for a reply, a hop and a cheer for a celebrated one, a flinch or a shrug for a failure, a line now and then for a tap and dizzy after three; Settings → Assistant → "Ten chats" turns the lines off and keeps the gestures; since 4.11.0 a life of its own (`.creatureAmbience`): on the home it looks round, stretches, rocks and bounces now and then, dozes off after 45 s alone (a tap wakes it) and, while "Ten chats" is on, daydreams of money things in pictures of light; in a chat it fidgets between replies, and every other thought while it works is a picture (a chart, a magnifier, a card); since 4.12.0 it wears an accessory of light (`accessory:` from `AssistantWardrobe`): a party hat from New Year's Eve to 2 January, a taqiya for Nauryz (21 to 23 March), a crown on a day it celebrated a reply, otherwise what the person chose in Ten's wardrobe, opened from a hanger at the top right of the assistant's home (`AssistantWardrobeView`: Ten trying on the accessory in the middle of DesignKit's `PickerCarousel` (4.14.0) under it, its name and, when locked, what opens it in the accent, wrapping in full; then the cards of one size, a still Ten in each with room for a two-line name and a lock when closed; scrolling puts an open accessory on at once and only tries a locked one on); glasses, headphones and the beanie are open from the start, sunglasses open for 7 days in a row with a record and the sleep mask for 30 (`TenRecordStreak`: a day the person added a record of their own, imports and a series' own payments not counted, one missed day a week allowed; state in `TenWardrobeStore`), the party hat for a first goal, the crown for a goal reached, the taqiya on Nauryz; the rest show dim with a lock and what opens them, and what opened stays open. Its daydreams on the home come from the person's data (`AssistantDaydreams`): the next payment within 3 days (its icon or a card), the goal closest to done (its icon, a trophy for one reached this week), rising spending (from the Insights' spike and trend cards), a debt due within a week, then a coffee, a star and a plane; pictures only, never an amount or a name. Since DesignKit 4.13.0 Ten is in the empty lists too (`MascotEmptyState` over `EmptyState(…) { artwork }`): goals, debts, subscriptions, deposits, loans, accounts, an empty history and "What Ten knows about me"; it says a line (`assistant.empty.*`) and points down at the button that adds the first one, or waves where there is none; "Ten chats" off keeps the gesture; errors, empty searches and empty details keep their icons, and so does every list where the assistant is not available. Since DesignKit 5.3.0 (`AssistantMetrics.mood`): a reply's mood is one of render_reply's nine, proud, surprised, love, a wink for playful and a shake for empty besides happy, worried and celebrating; a reply with a money card shows its currency's sign in a coin (`.glyph`, one-character signs only); after 3 tools it looks determined; at rest late at night, sleepy; while a statement is read it fills with light (`.working(progress:)`); its reactions play their haptics, with a word for a proud, a kind or a worrying reply (emotion `.sad`); the home's Ten follows the phone's tilt; the voice sheet's title is a small Ten listening to the voice level; a "Ten writes" card's mascot is `NoticeCardMetrics.leadingSize` (48 pt) and perks up once at a new message; a question sent enters with `.messageBubble(.outgoing)` (the history the chat opened with does not move); its notifications carry its still picture (insights.md, Signal notifications) |

---

## 8. Checklist for a UI change

1. Look for the component in the DesignKit Gallery and in DesignKit's design-system.md §0 first.
2. Missing, or needs a new parameter → a DesignKit PR (the porting checklist in its CLAUDE.md:
   neutral name, skeleton, Gallery page, snapshot test), then a thin adapter here if it takes a
   Tenra model.
3. Build the screen from the closest pattern in §4; amounts per §5.
   Every symbol is DesignKit's `Icon` (7.0.0): under 44 pt a glyph without a plate
   (`Icon("checkmark", size: AppIconSize.md)`, at the text style's size: caption → `xs`,
   bodySmall → `sm`, body → `md`; `scalesWithText: false` in a control of a fixed size), from
   44 pt a tile on its plate (`HeroSymbol` for a screen's big symbol). A toolbar's, menu's,
   tab's or segment's symbol stays an `Image`: iOS draws it. Never `systemName:` /
   `systemImage:`: `Image(symbol:)`, `UIImage.symbol(_:)`, `symbol:` on `Label`, `Button`,
   `Menu`, `Toggle`, `Tab`, so the symbol follows Phosphor (§2). Apple's stay only where
   another process draws them: App Shortcuts' `systemImageName:` and the Control Center control
   (`QuickAddControl`).
4. Strings in all 12 locales (CLAUDE.md rule #13), an action named as §4 Actions says; no em dashes in user-facing text.
5. `scripts/designkit_lint.sh` passes. A new `safeAreaBar` names its scroll edge style, a new `NavigationStack` carries `.softScrollEdges()` (§4).
6. Don't change a shipped screen's layout as a side effect; the owner checks UI on device.
