//
//  UsageEvents.swift
//  Tenra
//
//  How far new people get and whether they come back (docs/plan-sales.md §4,
//  docs/domains/analytics.md): milestones, each sent once per install, and counters, posted in
//  batches to Tenra's server (`POST /v1/events`, server/assistant/src/events.ts). No identifier
//  of the install, the person or the device; no amounts, texts or names: every value is from a
//  fixed list, the same lists as the server's. Each milestone's count in an install week is
//  the number of installs that reached it.
//
//  Off with Settings › Privacy › "Anonymous usage statistics" (on by default): nothing is queued
//  or sent and the buffer is emptied. Silent in tests, UI tests and the screenshot demo.
//

import Foundation

/// The screens counted at their first visit.
enum UsageScreen: String, Sendable {
    case home, history, analytics, finances, assistant, add
    case importTab = "import"
    case settings, paywall, wardrobe

    /// A tab's screen; the voice tab is a feature, not a screen.
    init?(tab: AppTab) {
        switch tab {
        case .home: self = .home
        case .analytics: self = .analytics
        case .finances: self = .finances
        case .assistant: self = .assistant
        case .ocr: self = .importTab
        case .plusAction: self = .add
        case .voice: return nil
        }
    }
}

/// Features counted once a day each.
enum UsageFeature: String, Sendable {
    case budget, goal, debt, loan, deposit, asset
    case csvExport = "csv_export"
    case yearReview = "year_review"
    case voice, statement
    /// The Analytics section.
    case analytics
}

/// The cards of Analytics as counted when one opens (`insight_card`): the kind of card, never
/// its category, merchant, account or amount.
enum UsageInsightCard {
    static let healthScore = "health_score"
    static let summary = "summary"
    static let balance = "balance"
    static let category = "category"
    static let subscription = "subscription"
    static let whatIf = "what_if"
    static let weekReview = "week_review"

    static func name(_ type: InsightType) -> String {
        switch type {
        case .topSpendingCategory: "top_category"
        case .spendingSpike: "spending_spike"
        case .monthOverMonthChange: "spending_change"
        case .averageDailySpending: "average_daily"
        case .incomeGrowth: "income_trend"
        case .incomeSourceBreakdown: "income_sources"
        case .budgetOverspend: "budget_over"
        case .budgetUnderutilized: "budget_under"
        case .projectedOverspend: "overspend_forecast"
        case .categoryTrend: "category_trend"
        case .subcategoryBreakdown: "subcategories"
        case .totalRecurringCost: "recurring_total"
        case .subscriptionGrowth: "recurring_growth"
        case .netCashFlow: "cash_flow"
        case .bestMonth: "records"
        case .projectedBalance: "balance_forecast"
        case .accountActivity: "account_activity"
        case .totalWealth: "money"
        case .wealthGrowth: "money_change"
        case .savingsRate: "savings_rate"
        case .emergencyFund: "emergency_fund"
        case .spendingForecast: "spending_forecast"
        case .yearOverYear: "year_over_year"
        case .accountDormancy: "idle_accounts"
        case .subscriptionPriceIncrease: "price_increase"
        case .largeTransaction: "large_expense"
        case .spendingByDay: "by_day"
        case .topMerchant: "top_merchant"
        case .averageCheckGrowth: "average_check"
        case .dailyAllowance: "for_today"
        case .netWorth: "net_worth"
        }
    }

    static func name(_ page: InsightsPage) -> String {
        switch page {
        case .healthScore: healthScore
        case .summary: summary
        case .balance: balance
        case .category: category
        case .merchant: name(.topMerchant)
        case .subscription: subscription
        case .whatIf: whatIf
        case .weekReview: weekReview
        }
    }

    /// A period chosen in the section (`insight_period`).
    static func name(_ granularity: InsightGranularity) -> String {
        switch granularity {
        case .week: "week"
        case .month: "month"
        case .quarter: "quarter"
        case .year: "year"
        case .allTime: "all_time"
        }
    }
}

enum UsageTenAction: String, Sendable {
    case asked
    case noticeOpened = "notice_opened"
    case noticeHidden = "notice_hidden"
}

/// How a message to Ten ended (`ten_turn`): drafted on the phone, answered by the model, or why
/// it was not.
enum UsageTenTurn: String, Sendable, CaseIterable {
    /// A plain record drafted on the phone without the model (AgentFastPath).
    case phone
    case answered
    /// The cloud was not allowed yet: the consent screen came instead.
    case consent
    case region
    /// The free answers are used up: the Pro card came instead.
    case limit
    /// No network at all; `dropped`, the connection was lost or went quiet during the turn
    /// (`networkConnectionLost`, `timedOut`), which `AssistantFailure` shows as offline too.
    case offline, dropped, busy, quota
    case proRequired = "pro_required"
    case unavailable, refused, unsupported
    case tooLong = "too_long"
    case failed

    /// The failure as counted: `dropped` apart from `offline`, by the URL error behind it.
    init(_ failure: AssistantFailure, error: Error) {
        if failure == .offline, let url = error as? URLError,
           url.code == .networkConnectionLost || url.code == .timedOut {
            self = .dropped
        } else {
            self.init(failure)
        }
    }

    init(_ failure: AssistantFailure) {
        switch failure {
        case .offline: self = .offline
        case .busy: self = .busy
        case .limitReached: self = .quota
        case .proRequired: self = .proRequired
        case .regionUnavailable: self = .region
        case .unavailable: self = .unavailable
        case .refused: self = .refused
        case .freeLimit: self = .limit
        case .unsupportedDevice: self = .unsupported
        case .tooLong: self = .tooLong
        case .generic: self = .failed
        }
    }
}

/// What a card of Ten's prepares (`ten_draft`), by its first operation; never its amount,
/// category or name. `phone` is a record the phone drafted from a message without the model.
enum UsageTenDraftKind: String, Sendable, CaseIterable {
    case phone, expense, income, transfer, budget, recurring, fact, goal
    case goalContribution = "goal_contribution"
    case debt
    case debtRepayment = "debt_repayment"
    case asset
    case assetValuation = "asset_valuation"
    case transactionEdit = "transaction_edit"
    case transactionDelete = "transaction_delete"
    case goalChange = "goal_change"
    case debtChange = "debt_change"
    case subscriptionState = "subscription_state"
    case reviewConfirm = "review_confirm"
    case categoryRename = "category_rename"
    case categoryMerge = "category_merge"
    case categoryDelete = "category_delete"
    case reminder
    case spendingReminder = "spending_reminder"
    case accountChange = "account_change"
    case feedback
    case merchantRule = "merchant_rule"
    case merchantBrand = "merchant_brand"
    case balanceCorrection = "balance_correction"
    case subcategoryTag = "subcategory_tag"
    case categoryCreate = "category_create"
    case plan

    static func of(_ operations: [AgentDraftOperation], isPlan: Bool, madeOnPhone: Bool) -> UsageTenDraftKind {
        if isPlan { return .plan }
        guard let first = operations.first else { return .plan }
        switch first {
        case .single(let draft): return madeOnPhone ? .phone : draft.type == .income ? .income : .expense
        case .transfer: return madeOnPhone ? .phone : .transfer
        case .budget: return .budget
        case .recurring: return .recurring
        case .fact: return .fact
        case .goal: return .goal
        case .goalContribution: return .goalContribution
        case .debt: return .debt
        case .debtRepayment: return .debtRepayment
        case .asset: return .asset
        case .assetValuation: return .assetValuation
        case .transactionEdit: return .transactionEdit
        case .transactionDelete: return .transactionDelete
        case .goalChange: return .goalChange
        case .debtChange: return .debtChange
        case .subscriptionState: return .subscriptionState
        case .reviewConfirm: return .reviewConfirm
        case .categoryRename: return .categoryRename
        case .categoryMerge: return .categoryMerge
        case .categoryDelete: return .categoryDelete
        case .reminder: return .reminder
        case .spendingReminder: return .spendingReminder
        case .accountChange: return .accountChange
        case .feedback: return .feedback
        case .merchantRule: return .merchantRule
        case .merchantBrand: return .merchantBrand
        case .balanceCorrection: return .balanceCorrection
        case .subcategoryTag: return .subcategoryTag
        case .categoryCreate: return .categoryCreate
        }
    }
}

/// What happened to a card of Ten's: prepared for the chat, saved, taken back with Undo, failed to
/// save, or changed by the person before saving. Prepared minus saved is what was left unsaved.
enum UsageTenDraftStatus: String, Sendable, CaseIterable {
    case prepared, saved, undone, failed, edited
}

/// What opened Tenra when it was not its icon (`open_via`, counted at the tap): an open with
/// no `open_via` a few seconds around it came from the icon or the app switcher.
enum UsageOpenVia: String, Sendable, CaseIterable {
    /// Ten's evening reminder (SpendingReminder).
    case reminder
    /// The one reminder the day after the install for someone who recorded nothing (FirstEntryNudge).
    case firstEntryNudge = "first_entry_nudge"
    /// The weekly digest.
    case digest
    /// An insight signal.
    case insight
    /// "Check a payment" after auto-capture (WalletReviewNotifier).
    case walletReview = "wallet_review"
    /// A subscription's payment reminder.
    case subscription
    /// "Time to import a statement" (StatementImportReminder).
    case importReminder = "import_reminder"
    /// Any other notification.
    case notification
    /// `tenra://add`: a widget, Control Center, a shortcut.
    case linkAdd = "link_add"
    /// `tenra://year-review`.
    case linkYearReview = "link_year_review"
    /// Another `tenra://` link.
    case linkOther = "link_other"
    /// A statement or a CSV opened in Tenra from another app.
    case file

    /// The notification a tap came from, by its identifier.
    static func notification(identifier: String) -> UsageOpenVia {
        if identifier == FirstEntryNudge.identifier { return .firstEntryNudge }
        if identifier.hasPrefix(SpendingReminder.identifierPrefix) { return .reminder }
        if identifier == WeeklyDigestScheduler.notificationId { return .digest }
        if identifier.hasPrefix(InsightSignalService.notificationIdPrefix) { return .insight }
        if identifier.hasPrefix(WalletReviewNotifier.identifierPrefix) { return .walletReview }
        if identifier.hasPrefix(StatementImportReminder.identifierPrefix) { return .importReminder }
        if identifier.hasPrefix("subscription_") { return .subscription }
        return .notification
    }

    /// The link or file that opened Tenra.
    static func url(_ url: URL) -> UsageOpenVia {
        guard url.scheme == AppCoordinator.urlScheme else { return .file }
        switch url.host() {
        case "add": return .linkAdd
        case "year-review": return .linkYearReview
        default: return .linkOther
        }
    }
}

/// The add form's life (`entry_form`): opened, an amount typed, saved, refused by validation, or
/// closed without saving. Opened minus saved is the form left unsaved.
enum UsageEntryFormStep: String, Sendable, CaseIterable {
    case opened, typed, saved, invalid, closed
}

/// Where the add form was opened from: PostHog's `entry_source` on `entry_form`.
enum UsageEntrySource: String, Sendable {
    /// A tap on a category in a grid (Home, an account).
    case grid
    /// A category handed in from outside: a widget's `tenra://add?category=`.
    case quick
    /// A category on Ten's first-entry card on Home (FirstEntryCard).
    case card
    /// A category's own page.
    case category
    /// An asset's page (its upkeep or sale).
    case asset
}

/// How an own entry was made: PostHog's `entry_method` on `entry`. Set just before the save
/// (`UsageEvents.expectEntry`); a record nobody announced is `other`.
enum UsageEntryMethod: String, Sendable, CaseIterable {
    /// The add form (the category grid, a widget's category).
    case form
    /// A card of Ten's saved.
    case ten
    /// Voice input.
    case voice
    /// Siri, a shortcut or a widget's "Log an expense" (App Intents).
    case intent
    /// Apple Pay auto-capture (the Wallet automation).
    case wallet
    case other
}

/// The one-time hints in a spotlight (FeatureTourState).
enum UsageHint: String, Sendable, CaseIterable {
    case homeCategories = "home_categories"
    case voiceStopOrb = "voice_stop"

    init(_ hint: FeatureTourState.Hint) {
        switch hint {
        case .homeCategories: self = .homeCategories
        case .voiceStopOrb: self = .voiceStopOrb
        }
    }
}

/// A hint shown, or lifted (a tap anywhere, a tap on what it points at, leaving the screen).
enum UsageHintStep: String, Sendable, CaseIterable {
    case shown, lifted
}

/// The App Store rating: Apple's prompt asked for, or the Settings row tapped.
enum UsageRatingAction: String, Sendable {
    /// Apple's prompt was asked for (RatingPromptService); Apple decides whether it shows.
    case asked
    /// "Rate Tenra" in Settings › About, which opens the App Store's review page.
    case settings
}

enum UsagePaywallStep: String, Sendable {
    /// `shown` when the sheet opens (also while it still checks the offerings), `ready` once
    /// RevenueCat's paywall with its prices is on screen: a `shown` with no `ready` before
    /// `closed` was closed during the check or its "temporarily unavailable" state.
    case shown, ready, closed
    case purchaseStarted = "purchase_started"
    case purchased, cancelled, failed, restored
}

/// Sent once per install.
enum UsageMilestone: Hashable, Sendable {
    case installed
    case onboardingStep(ActivationAttributes.OnboardingStepReached)
    case onboardingDone(ActivationAttributes.OnboardingOutcome)
    case firstScreen(UsageScreen)
    /// Own entries reached 1, 5, 10 or 50.
    case entries(Int)
    case reminderOn
    case notifications(granted: Bool)
    case captureFirst
    case widgetOn
    case tenOpened
    case paywallFirst(PaywallSource)
    case trialStarted
    case renewalOff
    case converted
    /// The first open on day 1, 2, 3, 7, 14 or 30 after the install.
    case returned(day: Int)
    /// An open on any day from 7 to 13.
    case returnedWeek2
    /// A step of the first day's path passed, a skipped one included (`UsageEvents.path`), so
    /// the report's steps only fall along the path.
    case path(String)

    /// The entry counts worth a milestone.
    static let entryMilestones = [1, 5, 10, 50]
    /// The days worth a return milestone.
    static let returnDays = [1, 2, 3, 7, 14, 30]

    var wire: (name: String, value: String) {
        switch self {
        case .installed: ("installed", "")
        case .onboardingStep(let step): ("onboarding", step.rawValue)
        case .onboardingDone(let outcome): ("onboarding_done", outcome.rawValue)
        case .firstScreen(let screen): ("first_screen", screen.rawValue)
        case .entries(let count): ("entries", String(count))
        case .reminderOn: ("reminder_on", "")
        case .notifications(let granted): ("notifications", granted ? "granted" : "denied")
        case .captureFirst: ("capture_first", "")
        case .widgetOn: ("widget_on", "")
        case .tenOpened: ("ten_opened", "")
        case .paywallFirst(let source): ("paywall_first", source.rawValue)
        case .trialStarted: ("trial_started", "")
        case .renewalOff: ("renewal_off", "")
        case .converted: ("converted", "")
        case .returned(let day): ("returned", String(day))
        case .returnedWeek2: ("returned", "week2")
        case .path(let step): ("path", step)
        }
    }

    /// What makes it once: the first outcome, gate or answer only; each step, screen, entry
    /// count and return day once.
    var onceKey: String {
        switch self {
        case .onboardingDone: "onboarding_done"
        case .paywallFirst: "paywall_first"
        case .notifications: "notifications"
        default: "\(wire.name):\(wire.value)"
        }
    }

    /// Its place on the first day's path (`furthest0`), if it is on it.
    fileprivate var pathStep: String? {
        switch self {
        case .onboardingStep(let step): step.rawValue
        case .onboardingDone: "onboarding_done"
        case .entries(1): "entry"
        case .reminderOn: "reminder"
        default: nil
        }
    }
}

/// Counted every time (features once a day).
enum UsageCounter: Equatable, Sendable {
    case open(cold: Bool)
    case entry
    case paywall(UsagePaywallStep, source: PaywallSource, plan: ProStatus.Plan?)
    case feature(UsageFeature)
    case ten(UsageTenAction)
    /// How a message to Ten ended.
    case tenTurn(UsageTenTurn)
    /// A card of Ten's and what became of it.
    case tenDraft(UsageTenDraftKind, UsageTenDraftStatus)
    /// "Не то" under a reply was sent, with its reason.
    case tenNotThat(AgentFeedbackMessage.ReplyReason)
    case moment(TenMomentEvent)
    case rating(UsageRatingAction)
    /// The second open in an ISO week: this install was active that week more than once. Sent
    /// once per install and week (`UsageEvents.noteOpen`).
    case activeWeek
    /// What opened the app, when it was not its icon.
    case openVia(UsageOpenVia)
    /// A step of the add form.
    case entryForm(UsageEntryFormStep)
    /// A one-time hint shown or lifted.
    case hint(UsageHint, UsageHintStep)
    /// A reminder scheduled for someone who recorded nothing yet (FirstEntryNudge), once.
    case nudge
    /// A card of Analytics opened (`UsageInsightCard`), and a period chosen there.
    case insightCard(InsightType)
    case insightPage(InsightsPage)
    case insightPeriod(InsightGranularity)

    var wire: (name: String, value: String) {
        switch self {
        case .open(let cold): ("open", cold ? "cold" : "warm")
        case .rating(let action): ("rating", action.rawValue)
        case .activeWeek: ("active_week", "")
        case .openVia(let via): ("open_via", via.rawValue)
        case .entryForm(let step): ("entry_form", step.rawValue)
        case .hint(let hint, let step): ("hint", "\(hint.rawValue):\(step.rawValue)")
        case .nudge: ("nudge", "first_entry")
        case .insightCard(let type): ("insight_card", UsageInsightCard.name(type))
        case .insightPage(let page): ("insight_card", UsageInsightCard.name(page))
        case .insightPeriod(let granularity): ("insight_period", UsageInsightCard.name(granularity))
        case .entry: ("entry", "")
        case .paywall(let step, let source, let plan):
            ("paywall", "\(step.rawValue):\(source.rawValue):\(Self.planName(plan))")
        case .feature(let feature): ("feature", feature.rawValue)
        case .ten(let action): ("ten", action.rawValue)
        case .tenTurn(let turn): ("ten_turn", turn.rawValue)
        case .tenDraft(let kind, let status): ("ten_draft", "\(kind.rawValue):\(status.rawValue)")
        case .tenNotThat(let reason): ("ten_not_that", reason.rawValue)
        case .moment(let event): ("moment", Self.momentName(event))
        }
    }

    private static func planName(_ plan: ProStatus.Plan?) -> String {
        switch plan {
        case .monthly?: "monthly"
        case .annual?: "annual"
        case .lifetime?: "lifetime"
        case .unknown?, nil: "none"
        }
    }

    /// The kind of moment, never the goal's, debt's or asset's name.
    private static func momentName(_ event: TenMomentEvent) -> String {
        switch event {
        case .goalReached: "goal"
        case .debtSettled: "debt"
        case .loanPaidOff: "loan"
        case .assetSold: "asset"
        case .budgetMonth: "budget"
        case .firstCapture: "capture"
        // A look is the wardrobe's news too.
        case .wardrobe, .look: "wardrobe"
        }
    }
}

/// What an own entry was, for PostHog only (`entry_type` on `entry`), so the first expense is a
/// funnel step of its own. Tenra's server never sees it: the wire's `entry` stays as it is.
enum UsageEntryType: String, Sendable {
    case expense, income, other

    /// A batch of own records counts one entry: an expense if it holds one, else income, else
    /// other (a transfer, a deposit top-up, a loan payment).
    static func of(_ transactions: [Transaction]) -> UsageEntryType {
        if transactions.contains(where: { $0.type == .expense }) { return .expense }
        if transactions.contains(where: { $0.type == .income }) { return .income }
        return .other
    }
}

/// What every event says about where the person is now.
struct UsageTraits: Equatable, Sendable {
    var plan = "free"
    var entries = 0
    var reminder = false
    var capture = false
    var onboarding = "none"
    /// How many accounts, deposits, loans, debts and assets are kept (`FreeLimit`): PostHog's
    /// person only, in ranges; Tenra's server never sees it.
    var kept: [FreeLimit: Int] = [:]
}

/// One event as the server reads it (`UsageEventWire` in server/assistant/src/events.ts).
nonisolated struct UsageEvent: Codable, Equatable, Sendable {
    var kind: String
    var name: String
    var value: String
    var cohort: String
    var day: Int
    var plan: String
    var entries: String
    var reminder: Bool
    var capture: Bool
    var onboarding: String
    var furthest0: String
    var build: String
    var ios: String
    var lang: String
}

@MainActor
final class UsageEvents {
    static let shared = UsageEvents()

    /// The Settings switch; on unless turned off.
    nonisolated static let enabledKey = "usage.enabled"
    nonisolated static let batchSize = 100
    nonisolated static let bufferLimit = 500
    nonisolated static let dailyLimit = 300
    /// Sends of one batch that may fail in a row before it is dropped.
    nonisolated static let maxFailures = 3

    /// Where the person is now; AppCoordinator sets it.
    var traits: () -> UsageTraits

    private let defaults: UserDefaults
    private let isSilent: Bool
    private let transport: (any UsageEventsTransport)?
    private var buffer: [Queued]
    private var sent: Set<String>
    private var nextID: Int
    private var failures = 0
    private var isFlushing = false
    /// `expectEntry`: the method and when it was said.
    private var expectedEntry: (method: UsageEntryMethod, at: Date)?

    private struct Queued: Codable, Equatable {
        let id: Int
        let event: UsageEvent
    }

    private enum Key {
        static let installedAt = "usage.installedAt"
        static let sent = "usage.sent"
        static let furthest0 = "usage.furthest0"
        static let dayCount = "usage.dayCount"
        static let featureDays = "usage.featureDays"
        static let buffer = "usage.buffer"
        static let ownEntries = "usage.ownEntries"
        static let proPhase = "usage.proPhase"
        /// `yyyy-Www|opens`: the opens of the current ISO week.
        static let weekOpens = "usage.weekOpens"
    }

    /// The highest day since install the server takes: older installs say 400.
    nonisolated static let maxDay = 400

    /// The first day's path, in order (`furthest0`).
    nonisolated static let path = ["none", "welcome", "currency", "account", "categories", "capture", "onboarding_done", "entry", "reminder"]

    init(
        defaults: UserDefaults = .standard,
        // nil: silent in tests, UI tests and the screenshot demo (PremiumManager.isAutomatedRun).
        isSilent: Bool? = nil,
        transport: (any UsageEventsTransport)? = HTTPUsageTransport.make(),
        traits: @escaping () -> UsageTraits = { UsageTraits() }
    ) {
        self.defaults = defaults
        self.isSilent = isSilent ?? PremiumManager.isAutomatedRun
        self.transport = transport
        self.traits = traits
        sent = Set(defaults.stringArray(forKey: Key.sent) ?? [])
        buffer = defaults.data(forKey: Key.buffer).flatMap { try? JSONDecoder().decode([Queued].self, from: $0) } ?? []
        nextID = (buffer.map(\.id).max() ?? 0) + 1
    }

    // MARK: - Switch

    var isEnabled: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: Self.enabledKey)
            if !newValue {
                buffer.removeAll()
                saveBuffer()
            }
        }
    }

    private var isActive: Bool { isEnabled && !isSilent }

    /// What is waiting to be sent, oldest first.
    var pending: [UsageEvent] { buffer.map(\.event) }

    // MARK: - Recording

    /// A milestone, once per install.
    func reach(_ milestone: UsageMilestone, now: Date = .now) {
        guard isActive else { return }
        ensureInstalled(now)
        let key = milestone.onceKey
        guard !sent.contains(key) else { return }
        let day = dayIndex(now)
        if day == 0, let step = milestone.pathStep { advanceFurthest(to: step, now: now) }
        // Milestones are few and once each: the day's cap is for counters only.
        append(kind: "m", wire: milestone.wire, day: day, now: now, capped: false)
        sent.insert(key)
        defaults.set(Array(sent), forKey: Key.sent)
    }

    /// A counter; a feature once a day. `posthog` adds properties that only PostHog sees.
    func count(_ counter: UsageCounter, now: Date = .now, posthog: [String: String] = [:]) {
        guard isActive else { return }
        ensureInstalled(now)
        if case .feature(let feature) = counter {
            var days = defaults.dictionary(forKey: Key.featureDays) as? [String: String] ?? [:]
            let today = Self.dayKey(now)
            guard days[feature.rawValue] != today else { return }
            days[feature.rawValue] = today
            defaults.set(days, forKey: Key.featureDays)
        }
        append(kind: "c", wire: counter.wire, day: dayIndex(now), now: now, posthog: posthog)
    }

    /// The app came to the front: the first time is the install; later, the return days, and
    /// the week's second open (`active_week`).
    func noteOpen(cold: Bool, now: Date = .now) {
        guard isActive else { return }
        ensureInstalled(now)
        let day = dayIndex(now)
        if UsageMilestone.returnDays.contains(day) { reach(.returned(day: day), now: now) }
        if (7...13).contains(day) { reach(.returnedWeek2, now: now) }
        count(.open(cold: cold), now: now)
        noteWeekOpen(now: now)
    }

    /// Counts the opens of the current ISO week (Monday to Sunday, the phone's time zone); the
    /// second one counts this install as active more than once that week.
    private func noteWeekOpen(now: Date) {
        let week = Self.cohort(installedAt: now)
        let stored = defaults.string(forKey: Key.weekOpens)?.split(separator: "|").map(String.init) ?? []
        let opens = (stored.count == 2 && stored[0] == week ? Int(stored[1]) ?? 0 : 0) + 1
        defaults.set("\(week)|\(opens)", forKey: Key.weekOpens)
        if opens == 2 { count(.activeWeek, now: now) }
    }

    /// How the next own record is made (`entry_method` in PostHog), said just before it is
    /// saved; it holds for a minute, so a save that fails does not tag a later record.
    func expectEntry(_ method: UsageEntryMethod, now: Date = .now) {
        expectedEntry = (method, now)
    }

    /// The method announced for a record made now, once (internal for the tests).
    func takeExpectedEntry(now: Date) -> UsageEntryMethod {
        defer { expectedEntry = nil }
        guard let expectedEntry, now.timeIntervalSince(expectedEntry.at) <= 60, now >= expectedEntry.at else { return .other }
        return expectedEntry.method
    }

    /// Records were added without an import (TransactionStore.onOwnRecords): the person's own
    /// ones (SpendingReminderPlan.isUserRecord, as the record streak) count one entry and move
    /// the own-entry count to its milestones 1, 5, 10 and 50. A series' payments, deposit
    /// interest and a statement's rows count nothing.
    func noteOwnRecords(_ transactions: [Transaction], now: Date = .now) {
        guard isActive else { return }
        let own = transactions.filter { SpendingReminderPlan.isUserRecord($0, now: now) }
        guard !own.isEmpty else { return }
        let total = defaults.integer(forKey: Key.ownEntries) + own.count
        defaults.set(total, forKey: Key.ownEntries)
        count(.entry, now: now, posthog: [
            "entry_type": UsageEntryType.of(own).rawValue,
            "entry_method": takeExpectedEntry(now: now).rawValue,
        ])
        for milestone in UsageMilestone.entryMilestones where total >= milestone {
            reach(.entries(milestone), now: now)
        }
    }

    /// The switch is off: Ten's turns go with `stats: false` (AgentServerClient). Read off the
    /// main actor.
    nonisolated static func isTurnedOff(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool == false
    }

    // MARK: - Sending

    /// Sends the oldest batch. Without a network it waits; one the server refuses three times in
    /// a row is dropped.
    func flush() async {
        guard isActive, !isFlushing, let transport, !buffer.isEmpty else { return }
        isFlushing = true
        defer { isFlushing = false }
        let batch = Array(buffer.prefix(Self.batchSize))
        let ids = Set(batch.map(\.id))
        do {
            try await transport.send(batch.map(\.event))
            failures = 0
            buffer.removeAll { ids.contains($0.id) }
        } catch let error as UsageSendError where error.dropsBatch {
            // The server refused it: a batch it refuses three times in a row would block the rest.
            failures += 1
            if failures >= Self.maxFailures {
                failures = 0
                buffer.removeAll { ids.contains($0.id) }
            }
        } catch {
            // Offline, timed out, cancelled, rate limited: the batch waits for the next send.
        }
        saveBuffer()
    }

    // MARK: - Pro

    /// Where the Pro entitlement stands, as the counts need it.
    enum ProPhase: String {
        case none, trialRenewing, trialOff, paid
        /// The trial ended and the first payment did not go through; the App Store tries again.
        case trialUnpaid
    }

    static func phase(of status: ProStatus?) -> ProPhase {
        guard let status else { return .none }
        if status.isTrial {
            if status.billingIssue { return .trialUnpaid }
            return status.willRenew ? .trialRenewing : .trialOff
        }
        return .paid
    }

    /// The milestones a move between phases reaches.
    static func proMilestones(from old: ProPhase, to new: ProPhase) -> [UsageMilestone] {
        let wasTrial = old == .trialRenewing || old == .trialOff || old == .trialUnpaid
        switch new {
        case .trialRenewing, .trialUnpaid: return wasTrial ? [] : [.trialStarted]
        case .trialOff:
            if old == .trialRenewing || old == .trialUnpaid { return [.renewalOff] }
            return old == .trialOff ? [] : [.trialStarted, .renewalOff]
        case .paid: return wasTrial ? [.converted] : []
        case .none: return []
        }
    }

    /// The entitlement as RevenueCat gives it now (PremiumManager): compared with the phase
    /// kept on the phone, so a trial that was paid while the app was closed still counts as
    /// converted on the next launch.
    func notePro(_ status: ProStatus?, now: Date = .now) {
        let new = Self.phase(of: status)
        let old = defaults.string(forKey: Key.proPhase).flatMap(ProPhase.init(rawValue:)) ?? .none
        guard new != old else { return }
        defaults.set(new.rawValue, forKey: Key.proPhase)
        for milestone in Self.proMilestones(from: old, to: new) { reach(milestone, now: now) }
    }

    // MARK: - Helpers

    /// The ISO-8601 week of the install, `yyyy-Www`, on a Gregorian calendar in the phone's time zone.
    nonisolated static func cohort(installedAt: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: installedAt)
        return String(format: "%04ld-W%02ld", parts.yearForWeekOfYear ?? 0, parts.weekOfYear ?? 0)
    }

    nonisolated static func entriesBucket(_ count: Int) -> String {
        switch count {
        case ..<1: "0"
        case 1: "1"
        case 2...4: "2-4"
        case 5...9: "5-9"
        case 10...49: "10-49"
        default: "50+"
        }
    }

    /// How many of a section are kept, for PostHog: "0" to "4", "5+".
    nonisolated static func keptBucket(_ count: Int) -> String {
        count >= 5 ? "5+" : String(max(0, count))
    }

    /// The app's language as the server accepts it: `ru`, `pt-BR`; anything else by its first two letters.
    nonisolated static func languageCode(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "en" }
        if raw.range(of: "^[a-z]{2}(-[A-Z]{2})?$", options: .regularExpression) != nil { return raw }
        let letters = raw.prefix(2).lowercased()
        return letters.range(of: "^[a-z]{2}$", options: .regularExpression) != nil ? letters : "en"
    }

    /// The build number as the server accepts it: digits only.
    nonisolated static func buildNumber(_ raw: String?) -> String {
        guard let raw, raw.range(of: "^\\d{1,6}$", options: .regularExpression) != nil else { return "0" }
        return raw
    }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    private static func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04ld-%02ld-%02ld", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The install day. A phone that used Tenra before these counts keeps its first day and
    /// sends no `installed`: its week is not a new install's.
    private var installedAt: Date? {
        defaults.object(forKey: Key.installedAt) as? Date
    }

    private func ensureInstalled(_ now: Date) {
        guard installedAt == nil else { return }
        let calendar = Self.calendar
        if let known = RatingPromptService.installDate(defaults: defaults),
           calendar.startOfDay(for: known) < calendar.startOfDay(for: now) {
            defaults.set(known, forKey: Key.installedAt)
            return
        }
        defaults.set(now, forKey: Key.installedAt)
        reach(.installed, now: now)
    }

    private func dayIndex(_ now: Date) -> Int {
        guard let installedAt else { return 0 }
        let calendar = Self.calendar
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: installedAt), to: calendar.startOfDay(for: now)).day ?? 0
        return min(max(0, days), Self.maxDay)
    }

    private var furthest0: String {
        defaults.string(forKey: Key.furthest0) ?? "none"
    }

    /// The first day went further: every step passed on the way, skipped ones included, is a
    /// `path` milestone.
    private func advanceFurthest(to step: String, now: Date) {
        guard let new = Self.path.firstIndex(of: step), let old = Self.path.firstIndex(of: furthest0), new > old else { return }
        defaults.set(step, forKey: Key.furthest0)
        for passed in Self.path[(old + 1)...new] { reach(.path(passed), now: now) }
    }

    private func append(
        kind: String, wire: (name: String, value: String), day: Int, now: Date, capped: Bool = true,
        posthog: [String: String] = [:]
    ) {
        // The day's cap for counters: past it, that day's counters are dropped.
        if capped {
            let today = Self.dayKey(now)
            let stored = defaults.string(forKey: Key.dayCount)?.split(separator: "|").map(String.init) ?? []
            let countToday = stored.count == 2 && stored[0] == today ? Int(stored[1]) ?? 0 : 0
            guard countToday < Self.dailyLimit else { return }
            defaults.set("\(today)|\(countToday + 1)", forKey: Key.dayCount)
        }

        let person = self.traits()
        let event = UsageEvent(
            kind: kind,
            name: wire.name,
            value: wire.value,
            cohort: Self.cohort(installedAt: installedAt ?? now),
            day: day,
            plan: person.plan,
            entries: Self.entriesBucket(person.entries),
            reminder: person.reminder,
            capture: person.capture,
            onboarding: person.onboarding,
            furthest0: furthest0,
            build: Self.buildNumber(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String),
            ios: String(ProcessInfo.processInfo.operatingSystemVersion.majorVersion),
            lang: Self.languageCode(Bundle.main.preferredLocalizations.first)
        )
        buffer.append(Queued(id: nextID, event: event))
        nextID += 1
        // PostHog sees the same events, by person (ProductAnalytics; off without its key).
        if self === Self.shared { ProductAnalytics.shared.mirror(event, extra: posthog, kept: person.kept) }
        if buffer.count > Self.bufferLimit { buffer.removeFirst(buffer.count - Self.bufferLimit) }
        saveBuffer()
    }

    private func saveBuffer() {
        defaults.set(try? JSONEncoder().encode(buffer), forKey: Key.buffer)
    }
}
