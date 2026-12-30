//
//  InsightsViewModel.swift
//  Tenra
//

import Foundation
import SwiftUI
import Observation
import os

@Observable
@MainActor
final class InsightsViewModel {
    // MARK: - Logger

    private nonisolated static let logger = Logger(subsystem: "Tenra", category: "InsightsViewModel")

    // MARK: - Dependencies

    @ObservationIgnored private let insightsService: InsightsService
    @ObservationIgnored private let transactionStore: TransactionStore
    @ObservationIgnored private let transactionsViewModel: TransactionsViewModel

    // MARK: - Push-model cache

    /// Pre-computed insights keyed by granularity.
    /// Populated in background when data changes; read instantly on tab open.
    @ObservationIgnored private var precomputedInsights: [InsightGranularity: [Insight]] = [:]

    /// Pre-computed period data points keyed by granularity.
    @ObservationIgnored private var precomputedPeriodPoints: [InsightGranularity: [PeriodDataPoint]] = [:]

    /// Pre-computed period totals keyed by granularity.
    private struct PeriodTotals: Sendable {
        let income: Double
        let expenses: Double
        let netFlow: Double
        // Bucket-only slice (current + previous bucket).
        let currentBucketIncome: Double
        let currentBucketExpenses: Double
        let currentBucketNetFlow: Double
        let previousBucketIncome: Double
        let previousBucketExpenses: Double
        let previousBucketNetFlow: Double
    }
    @ObservationIgnored private var precomputedTotals: [InsightGranularity: PeriodTotals] = [:]

    /// How the running period of each granularity goes (none for `.allTime`).
    @ObservationIgnored private var precomputedOverviews: [InsightGranularity: PeriodOverview] = [:]

    /// Background recompute task handle — cancelled and replaced on each data change.
    /// Non-nil means a full recompute is in flight (every granularity will be populated).
    @ObservationIgnored private var recomputeTask: Task<Void, Never>?

    /// Monotonic token identifying the current recompute. MainActor writes from a detached
    /// task only land if their captured generation still matches — so a superseded/cancelled
    /// task can never clobber the cache with stale data.
    @ObservationIgnored private(set) var computeGeneration = 0

    /// The generation current when the date and amount formats last changed: the first pass
    /// started after it (a higher generation) wrote its text in the new formats, and it rewrites
    /// the signals already scheduled. A pass already running when they changed wrote the old
    /// formats, so it never takes the rewrite.
    @ObservationIgnored private var signalRewriteAfterGeneration: Int?

    /// Debounce task — coalesces rapid mutation bursts into a single recompute.
    @ObservationIgnored private var debounceTask: Task<Void, Never>?

    /// Used only as internal guard in onAppear().
    @ObservationIgnored private(set) var isStale: Bool = true

    /// Tracks whether Insights tab is currently visible.
    /// When not visible, invalidateAndRecompute() only marks stale (no background compute).
    @ObservationIgnored private var isVisible: Bool = false

    // MARK: - Observable State

    private(set) var insights: [Insight] = []
    private(set) var isLoading: Bool = false
    /// The feed has been computed once: until then the screen shows its skeleton, and the
    /// content replaces it (`.skeletonReveal`); later recomputes keep the content on screen.
    private(set) var hasComputed = false
    private(set) var errorMessage: String?
    private(set) var periodDataPoints: [PeriodDataPoint] = []
    private(set) var totalIncome: Double = 0
    private(set) var totalExpenses: Double = 0
    private(set) var netFlow: Double = 0
    // Current bucket totals (the actual current period — e.g. this month).
    // Distinct from totalIncome/totalExpenses/netFlow which are cumulative across
    // the data window used by charts.
    private(set) var currentBucketIncome: Double = 0
    private(set) var currentBucketExpenses: Double = 0
    private(set) var currentBucketNetFlow: Double = 0
    // Previous bucket totals — same period, one bucket earlier — for MoM delta.
    private(set) var previousBucketIncome: Double = 0
    private(set) var previousBucketExpenses: Double = 0
    private(set) var previousBucketNetFlow: Double = 0
    /// Localised label for the current bucket ("May 2026", "Q2 2026", "Last 7 days").
    private(set) var currentBucketLabel: String = ""
    /// Total spendable balance across all accounts included in the Finances total
    /// (non-loan, `includeInBalance`). Period-independent — mirrors the home total.
    /// Recomputed on each background recompute from the balance snapshot.
    private(set) var availableBalance: Double = 0
    /// Latest computed available balance, applied to the published `availableBalance`
    /// from `applyPrecomputed` so its numeric-roll animation fires at reveal time
    /// alongside the bucket totals (setting it earlier rolled while still hidden).
    @ObservationIgnored private var pendingAvailableBalance: Double = 0
    /// Net worth's parts kept outside the accounts (assets at the person's share, open personal
    /// debts), read on the main actor when a pass starts. Set by AppCoordinator.
    @ObservationIgnored var netWorthHoldings: () -> NetWorthCalculator.Holdings = { .empty }
    /// The person's merchant brands and linked operations (MerchantGroupStore), read on the
    /// main actor when a pass starts. Set by AppCoordinator, which recomputes when they change.
    @ObservationIgnored var merchantBrands: () -> MerchantBrands = { .none }
    /// How the running period goes, day by day: the chart at the top of the screen; nil for all time.
    private(set) var overview: PeriodOverview?
    /// The month's insights, whatever period is shown: what needs attention, the reserve and the
    /// list of figures do not follow the period. The shown period's until the month's are computed.
    private(set) var steadyInsights: [Insight] = []
    /// The months, whatever period is shown: all time's bars.
    private(set) var monthPoints: [PeriodDataPoint] = []
    /// Last week's purchases far above the usual, in the first days of a week (WeekReview).
    private(set) var weekReview: WeekReview?
    /// Days since the first record, today counted: the screen's first days (InsightsView).
    private(set) var recordedDays = 0
    /// Financial Health Score (computed once per recompute cycle, using .month granularity data)
    private(set) var healthScore: FinancialHealthScore? = nil

    // MARK: - Granularity (replaces TimeFilter for Insights)

    /// Settable from View via @Bindable — didSet handles applyPrecomputed side-effect.
    var currentGranularity: InsightGranularity = .month {
        didSet {
            guard oldValue != self.currentGranularity else { return }
            Self.logger.debug("🧠 [InsightsVM] granularity → \(self.currentGranularity.rawValue, privacy: .public)")
            if precomputedInsights[self.currentGranularity] != nil {
                self.applyPrecomputed(for: self.currentGranularity)
            } else if recomputeTask != nil {
                // A full recompute is already in flight — it computes EVERY granularity and
                // applies the current one on completion. Just show loading and wait. Starting a
                // new load here (the old behaviour) cancelled the in-flight phase 2 that
                // populates the other granularities, so rapid switching left the cache
                // perpetually incomplete and the cards lagged a step behind / showed all-time.
                self.isLoading = true
            } else {
                self.loadInsightsBackground()
            }
        }
    }

    /// Legacy: kept for CategoryDeepDive compatibility until it is migrated to granularity.
    private(set) var currentTimeFilter: TimeFilter = TimeFilter(preset: .allTime)

    // MARK: - Computed Properties

    var baseCurrency: String {
        transactionStore.baseCurrency
    }

    var hasData: Bool {
        // Read the Observable scalar mirror (`transactionsCount`) instead of
        // `transactions.isEmpty`. The latter subscribes the entire 19k-tx array
        // and re-evaluates the whole Insights feed on every transaction mutation.
        transactionStore.transactionsCount > 0
    }

    // MARK: - Lifecycle

    deinit {
        recomputeTask?.cancel()
        debounceTask?.cancel()
    }

    // MARK: - Init

    init(
        insightsService: InsightsService,
        transactionStore: TransactionStore,
        transactionsViewModel: TransactionsViewModel
    ) {
        self.insightsService = insightsService
        self.transactionStore = transactionStore
        self.transactionsViewModel = transactionsViewModel
    }

    // MARK: - Public Methods

    /// Called when the user switches granularity (instant — reads precomputed data).
    func switchGranularity(_ granularity: InsightGranularity) {
        currentGranularity = granularity  // didSet handles guard + applyPrecomputed
    }

    /// Called when Insights tab appears — triggers computation if stale.
    /// When data is fresh, reads from precomputed cache (0ms).
    func onAppear() {
        isVisible = true
        if isStale || precomputedInsights[currentGranularity] == nil {
            Self.logger.debug("🧠 [InsightsVM] onAppear — stale or cache MISS, loading")
            isStale = false
            loadInsightsBackground()
        } else {
            Self.logger.debug("🧠 [InsightsVM] onAppear — cache HIT (instant)")
            applyPrecomputed(for: currentGranularity)
        }
    }

    /// Called when Insights tab disappears.
    func onDisappear() {
        isVisible = false
    }

    /// Marks stale and wipes caches.
    /// Only schedules background recompute when the Insights tab is currently visible.
    /// When not visible, onAppear() triggers recompute lazily when user navigates to Insights.
    /// When visible, debounces (800ms) and recomputes only the current granularity for speed.
    func invalidateAndRecompute() {
        Self.logger.debug("🔄 [InsightsVM] invalidateAndRecompute — marking stale (visible=\(self.isVisible))")
        precomputedInsights = [:]
        precomputedPeriodPoints = [:]
        precomputedTotals = [:]
        precomputedOverviews = [:]
        isStale = true
        recomputeTask?.cancel()
        debounceTask?.cancel()

        guard isVisible else { return }

        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.loadInsightsBackground()
        }
    }

    func invalidateCache() {
        invalidateAndRecompute()
    }

    /// Wipe caches directly and trigger immediate (non-debounced) background load.
    func refreshInsights() {
        Self.logger.debug("🔄 [InsightsVM] refreshInsights — manual refresh")
        precomputedInsights = [:]
        precomputedPeriodPoints = [:]
        precomputedTotals = [:]
        precomputedOverviews = [:]
        recomputeTask?.cancel()
        debounceTask?.cancel()
        isStale = false
        loadInsightsBackground()
    }

    /// Recomputes now, whether Analytics shows or not, and returns once the pass is over (its
    /// results applied, the weekly digest and the signals handed over). A format change needs
    /// it: `invalidateAndRecompute` waits for Analytics to appear, and the digest and the
    /// pending signals are written from the pass.
    ///
    /// A pass replaced by a newer one is followed to that one. A pass `invalidateAndRecompute`
    /// cancels while Analytics is hidden leaves the insights stale with nothing running (or
    /// writes what it had before the data changed): then it asks again, a few times at most, so
    /// the wait ends with a whole pass over the current data.
    func refreshInsightsAndWait() async {
        refreshInsights()
        var attempts = 1
        while true {
            // The pass under way; a newer one that replaced it is waited for too.
            while let task = recomputeTask {
                let generation = computeGeneration
                await task.value
                guard computeGeneration != generation else { break }
            }
            guard isStale, attempts < Self.refreshAttempts else { return }
            attempts += 1
            refreshInsights()
        }
    }

    /// Passes `refreshInsightsAndWait` asks for while data changes keep cancelling them.
    private static let refreshAttempts = 4

    /// The formats changed (AppCoordinator.formatsDidChange): the first pass that starts from
    /// now on rewrites the signals already scheduled with its text. A second change before that
    /// pass starts moves the boundary to it.
    func rewritePendingSignalsWithNextPass() {
        signalRewriteAfterGeneration = computeGeneration
    }

    /// Whether the pass of `generation` rewrites the pending signals: once, for the first pass
    /// started after the last format change.
    func takesPendingSignalRewrite(generation: Int) -> Bool {
        guard let after = signalRewriteAfterGeneration, generation > after else { return false }
        signalRewriteAfterGeneration = nil
        return true
    }

    // MARK: - Category Deep Dive

    /// Everything a category drill-down's pages depend on (CLAUDE.md ⚠️ #12). The deep
    /// dive reloads whenever it changes: transactions (in-place edits included), base
    /// currency, FX rates, the granularity and its period window, subcategory links,
    /// account logos, the day (the realized-only gate moves at midnight) and the formats (the
    /// pages' period headings are day dates).
    struct CategoryDeepDiveKey: Equatable {
        let mutationVersion: Int
        let transactionCount: Int
        let baseCurrency: String
        let ratesVersion: Int
        let granularity: InsightGranularity
        let periodKeys: [String]
        let subcategoriesVersion: Int
        let accountsVersion: Int
        let accountCount: Int
        let day: Date
        let formats: ResolvedFormats
    }

    /// Read from a view's `body` as its `.task(id:)`. `mutationVersion` and
    /// `accountsMutationVersion` are @ObservationIgnored, so the observable arrays are
    /// read alongside them: that is what re-evaluates the body on every mutation
    /// (the `transactionsCount` mirror misses in-place edits).
    var categoryDeepDiveKey: CategoryDeepDiveKey {
        CategoryDeepDiveKey(
            mutationVersion: transactionStore.mutationVersion,
            transactionCount: transactionStore.transactions.count,
            baseCurrency: baseCurrency,
            ratesVersion: transactionStore.currencyRatesVersion,
            granularity: currentGranularity,
            periodKeys: periodDataPoints.map { $0.key },
            subcategoriesVersion: transactionStore.subcategoriesMutationVersion,
            accountsVersion: transactionStore.accountsMutationVersion,
            accountCount: transactionStore.accounts.count,
            day: Calendar.current.startOfDay(for: Date()),
            formats: FormatSettings.snapshot
        )
    }

    /// One page per period of the current granularity — the periods the paged
    /// breakdown steps through (current → first transaction; the 52-week window for
    /// `.week`) — so the deep dive pages between them without recomputing.
    ///
    /// The O(N) walk runs off the main actor over a copy-on-write snapshot (CLAUDE.md
    /// ⚠️ #9); only O(subcategories) and O(pages) work stays here.
    ///
    /// - Parameter isExpenseContext: drilled in from a spending breakdown (expenses
    ///   only) or from income sources (income only).
    func categoryDeepDivePages(
        categoryName: String,
        isExpenseContext: Bool
    ) async -> (pages: [CategoryDeepDivePage], granularity: InsightGranularity, currency: String) {
        let granularity = currentGranularity
        let currency = baseCurrency
        let pointKeys = periodDataPoints.map { $0.key }
        let periodKeys = pointKeys.isEmpty ? [granularity.currentPeriodKey] : pointKeys
        let counted = CountedMoney(accounts: transactionStore.accounts)
        let ledger = transactionStore.transactions
        let groupsByAccount = InsightsService.DeepDiveGrouping.forCategory(categoryName).groupsByAccount

        // Subcategory rows read the LINKED subcategory: the add flow leaves the legacy
        // `tx.subcategory` nil. Only the id → name map is built here (O(subcategories));
        // the per-transaction lookups happen in the detached walk.
        let subcategoryIdsByTx: [String: [String]] = groupsByAccount
            ? [:]
            : transactionStore.subcategoryIdsByTransactionId
        let subcategoryNameById: [String: String] = groupsByAccount
            ? [:]
            : transactionStore.subcategoryById.mapValues { $0.name }

        let periods = await Task.detached(priority: .userInitiated) {
            InsightsService.categoryDeepDivePeriods(
                categoryName: categoryName,
                bucket: isExpenseContext ? .expense : .income,
                transactions: counted.transactions(ledger),
                granularity: granularity,
                periodKeys: periodKeys,
                baseCurrency: currency,
                rates: RateSnapshot(),
                subcategoryName: { txId in
                    guard let subcategoryId = subcategoryIdsByTx[txId]?.first else { return nil }
                    return subcategoryNameById[subcategoryId]
                }
            )
        }.value

        // Synthetic categories break down by account (loans / deposits), and their rows
        // carry the account's own logo. The builder is nonisolated and can't read the
        // store, so the logos are attached here — the row id IS the account id there.
        let pages = periods.map { period in
            CategoryDeepDivePage(
                period: period,
                items: period.rows.map { row in
                    SubcategoryBreakdownItem(
                        id: row.id,
                        name: row.name,
                        amount: row.amount,
                        percentage: row.percentage,
                        iconSource: groupsByAccount ? transactionStore.accountById[row.id]?.iconSource : nil
                    )
                }
            )
        }
        return (pages, granularity, currency)
    }

    // MARK: - Private: Background Loading

    /// Two-phase progressive loading.
    /// First computes only the current (priority) granularity and writes to UI immediately.
    /// Then computes the remaining granularities + health score, then does a final UI update.
    private func loadInsightsBackground() {
        // Guard against startup race — if transactions haven't loaded yet, stay stale.
        guard !transactionStore.transactions.isEmpty else { return }
        isStale = false
        debounceTask?.cancel()
        isLoading = true
        recomputeTask?.cancel()
        computeGeneration &+= 1
        let myGen = computeGeneration

        // Capture everything needed on the background thread while on MainActor
        let currency = baseCurrency
        let cacheManager = transactionsViewModel.cacheManager
        let currencyService = transactionsViewModel.currencyService
        let service = insightsService
        // Accounts outside the total balance are outside Analytics (CountedMoney).
        let counted = CountedMoney(accounts: transactionStore.accounts)
        let allTransactions = counted.transactions(transactionStore.transactions)
        let balanceSnapshot = makeBalanceSnapshot()
        // Pre-capture @MainActor model snapshots for off-main-thread computation.
        let categoriesSnapshot  = Array(transactionStore.categories)
        let recurringSnapshot   = counted.series(transactionStore.recurringSeries)
        let accountsSnapshot    = Array(transactionStore.accounts)
        let priorityGranularity = currentGranularity  // show this one first
        // Total spendable balance (non-loan, included-in-balance accounts) — period-independent.
        // Stored as pending and published from applyPrecomputed so the numeric-roll animation
        // fires at reveal time alongside the bucket totals (not while still hidden by contentReveal).
        // Each balance in the base currency (InsightsService.baseBalance), as the wealth card.
        let balanceOf: (String) -> Double = { balanceSnapshot[$0] ?? 0 }
        self.pendingAvailableBalance = accountsSnapshot
            .filter { !$0.isLoan && $0.includeInBalance }
            .reduce(0.0) { total, account in
                total + InsightsService.baseBalance(of: account, balanceFor: balanceOf, baseCurrency: currency)
            }
        // Bundle all snapshots into DataSnapshot for nonisolated computation
        let snapshot = InsightsService.DataSnapshot(
            transactions: allTransactions,
            categories: categoriesSnapshot,
            recurringSeries: recurringSnapshot,
            accounts: accountsSnapshot,
            balanceFor: { [balanceSnapshot] id in balanceSnapshot[id] ?? 0 },
            loansPaidElsewhere: counted.loansPaidElsewhere(transactionStore.transactions),
            netWorthHoldings: netWorthHoldings(),
            merchantBrands: merchantBrands()
        )
        let oftenAsked = WeekReviewAnswers.shared.often

        recomputeTask = Task.detached(priority: .userInitiated) { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    // Only the current generation clears loading — a superseded task must not
                    // flip isLoading while a newer recompute is running.
                    guard let self, self.computeGeneration == myGen, self.isLoading else { return }
                    self.isLoading = false
                    self.hasComputed = true
                }
            }
            guard let self, !Task.isCancelled else { return }
            let totalStart = ContinuousClock.now
            Self.logger.debug("🔧 [InsightsVM] Background recompute START (detached)")

            // Build PreAggregatedData once — single O(N) pass for all granularities.
            // Pass `recurringSnapshot` so the build pre-computes `seriesMonthlyEquivalents`
            // (otherwise HealthScore + Recurring + Forecasting each call CurrencyConverter.convertSync per series).
            let preAggStart = ContinuousClock.now
            let preAggregated = InsightsService.PreAggregatedData.build(
                from: allTransactions,
                baseCurrency: currency,
                recurringSeries: recurringSnapshot
            )
            let preAggDur = preAggStart.duration(to: .now)
            let preAggMs = Int(preAggDur.components.seconds * 1000) + Int(preAggDur.components.attoseconds / 1_000_000_000_000_000)
            Self.logger.debug("⏱ [InsightsVM] PreAggregatedData.build(): \(preAggMs)ms")

            var newInsights = [InsightGranularity: [Insight]]()
            var newPoints   = [InsightGranularity: [PeriodDataPoint]]()
            var newTotals   = [InsightGranularity: PeriodTotals]()
            var newOverviews = [InsightGranularity: PeriodOverview]()
            let rates = RateSnapshot()
            // One figure for the month's end, for every place that names it (MonthProjection).
            let projection = InsightsService.monthProjection(
                transactions: allTransactions,
                recurringSeries: recurringSnapshot,
                categories: categoriesSnapshot,
                accounts: accountsSnapshot.filter { !snapshot.loansPaidElsewhere.contains($0.id) },
                baseCurrency: currency,
                rates: rates,
                spentSoFar: preAggregated.lastMonthlyTotals(1).first?.totalExpenses ?? 0
            )
            let overview: (InsightGranularity) -> PeriodOverview? = { granularity in
                PeriodOverview.build(
                    granularity: granularity,
                    transactions: allTransactions,
                    firstRecord: preAggregated.firstDate,
                    baseCurrency: currency,
                    rates: rates,
                    projection: projection,
                    brands: snapshot.merchantBrands
                )
            }
            let recorded = PeriodOverview.recordedDays(firstRecord: preAggregated.firstDate, now: Date())
            let review = WeekReview.make(
                transactions: allTransactions, baseCurrency: currency, rates: rates,
                brands: snapshot.merchantBrands, often: oftenAsked, calendar: snapshot.calendar
            )

            // ── Priority granularity → early UI update ──────────────
            guard !Task.isCancelled else { return }

            let p1Start = ContinuousClock.now
            let phase1Result = service.computeGranularities(
                [priorityGranularity],
                transactions: allTransactions,
                baseCurrency: currency,
                cacheManager: cacheManager,
                currencyService: currencyService,
                snapshot: snapshot,
                firstTransactionDate: preAggregated.firstDate,
                preAggregated: preAggregated,
                sharedInsights: nil
            )
            let p1Dur = p1Start.duration(to: .now)
            let p1Ms = Int(p1Dur.components.seconds * 1000) + Int(p1Dur.components.attoseconds / 1_000_000_000_000_000)
            // Capture shared insights for reuse in remaining granularities
            let sharedInsights = phase1Result.sharedInsights

            for gran in [priorityGranularity] {
                guard let result = phase1Result.results[gran] else { continue }
                let pts = result.periodPoints
                var income: Double = 0; var expenses: Double = 0
                for p in pts { income += p.income; expenses += p.expenses }
                let curTotals = Self.bucketTotals(in: pts, forKey: gran.currentPeriodKey)
                let prevTotals = InsightsService.previousTotalsToDate(gran, transactions: allTransactions, baseCurrency: currency)
                newInsights[gran] = result.insights
                newOverviews[gran] = overview(gran)
                newPoints[gran]   = pts
                newTotals[gran]   = PeriodTotals(
                    income: income, expenses: expenses, netFlow: income - expenses,
                    currentBucketIncome: curTotals.income,
                    currentBucketExpenses: curTotals.expenses,
                    currentBucketNetFlow: curTotals.income - curTotals.expenses,
                    previousBucketIncome: prevTotals.income,
                    previousBucketExpenses: prevTotals.expenses,
                    previousBucketNetFlow: prevTotals.income - prevTotals.expenses
                )
                Self.logger.debug("🔧 [InsightsVM] Gran .\(gran.rawValue, privacy: .public) — \(result.insights.count) insights, \(pts.count) pts")
            }
            Self.logger.debug("⏱ [InsightsVM] Priority gran (.\(priorityGranularity.rawValue, privacy: .public)): \(p1Ms)ms — shared=\(sharedInsights.count)")

            guard !Task.isCancelled else { return }

            // Health score needs only .month period data, which is fully derivable
            // from preAggregated — compute it NOW and publish with the phase-1 write.
            // It used to be computed after phase 2, so the badge popped in seconds
            // after the rest of the feed. When priority == .month we reuse the
            // phase-1 points; otherwise we build them via the SAME preAggregated
            // path phase 2 will use for .month (identical result, O(months) cost).
            let monthPointsForScore = newPoints[.month] ?? service.computePeriodDataPointsFromPreAggregated(
                preAggregated: preAggregated,
                granularity: .month,
                firstTransactionDate: preAggregated.firstDate,
                calendar: snapshot.calendar
            )
            // Full months only, so the score does not fall until payday (healthWindow).
            let scoreWindow = InsightsService.healthWindow(monthPointsForScore, firstRecord: preAggregated.firstDate)
            var monthIncome = 0.0; var monthExpenses = 0.0
            for p in scoreWindow { monthIncome += p.income; monthExpenses += p.expenses }
            var healthScoreDraft = service.computeHealthScore(
                totalIncome: monthIncome,
                totalExpenses: monthExpenses,
                latestNetFlow: scoreWindow.last?.netFlow ?? 0,
                monthsInWindow: scoreWindow.count,
                baseCurrency: currency,
                balanceFor: { balanceSnapshot[$0] ?? 0 },
                allTransactions: allTransactions,
                categories: categoriesSnapshot,
                recurringSeries: recurringSnapshot,
                accounts: accountsSnapshot,
                preAggregated: preAggregated
            )
            // The trend on the health hero: the score at the end of last month.
            if healthScoreDraft.totalIncomeWindow > 0 {
                healthScoreDraft.previousScore = service.computePreviousHealthScore(
                    monthPoints: monthPointsForScore,
                    baseCurrency: currency,
                    balanceFor: { balanceSnapshot[$0] ?? 0 },
                    allTransactions: allTransactions,
                    categories: categoriesSnapshot,
                    recurringSeries: recurringSnapshot,
                    accounts: accountsSnapshot,
                    preAggregated: preAggregated
                )
            }
            let computedHealthScore = healthScoreDraft

            // Show the current granularity immediately — user sees real data, not zeros
            let phase1Insights = newInsights
            let phase1Points   = newPoints
            let phase1Totals   = newTotals
            let phase1Overviews = newOverviews
            await MainActor.run { [weak self] in
                // Skip if this task was superseded — writing would clobber the newer task's cache.
                guard let self, self.computeGeneration == myGen else { return }
                // Merge, don't replace: replacing wiped the other granularities' precomputed
                // data until phase 2 finished, so switching granularity mid-flight showed
                // empty/stale cards. Merging keeps already-computed granularities available.
                self.precomputedInsights.merge(phase1Insights) { _, new in new }
                self.precomputedPeriodPoints.merge(phase1Points) { _, new in new }
                self.precomputedTotals.merge(phase1Totals) { _, new in new }
                self.precomputedOverviews.merge(phase1Overviews) { _, new in new }
                self.recordedDays = recorded
                self.weekReview = review
                self.healthScore = computedHealthScore
                self.applyPrecomputed(for: self.currentGranularity)
                Self.logger.debug("🔧 [InsightsVM] Priority gran done — .\(priorityGranularity.rawValue, privacy: .public) shown early (health score included)")
            }

            // ── Remaining granularities ─────────────────────────────
            let remainingGrans = InsightGranularity.allCases.filter { $0 != priorityGranularity }
            guard !Task.isCancelled else { return }

            let p2Start = ContinuousClock.now
            let phase2Result = service.computeGranularities(
                remainingGrans,
                transactions: allTransactions,
                baseCurrency: currency,
                cacheManager: cacheManager,
                currencyService: currencyService,
                snapshot: snapshot,
                firstTransactionDate: preAggregated.firstDate,
                preAggregated: preAggregated,
                sharedInsights: sharedInsights
            )
            let p2Dur = p2Start.duration(to: .now)
            let p2Ms = Int(p2Dur.components.seconds * 1000) + Int(p2Dur.components.attoseconds / 1_000_000_000_000_000)
            Self.logger.debug("⏱ [InsightsVM] Remaining grans (\(remainingGrans.count)): \(p2Ms)ms")

            for (gran, result) in phase2Result.results {
                let pts = result.periodPoints
                var income: Double = 0; var expenses: Double = 0
                for p in pts { income += p.income; expenses += p.expenses }
                let curTotals = Self.bucketTotals(in: pts, forKey: gran.currentPeriodKey)
                let prevTotals = InsightsService.previousTotalsToDate(gran, transactions: allTransactions, baseCurrency: currency)
                newInsights[gran] = result.insights
                newOverviews[gran] = overview(gran)
                newPoints[gran]   = pts
                newTotals[gran]   = PeriodTotals(
                    income: income, expenses: expenses, netFlow: income - expenses,
                    currentBucketIncome: curTotals.income,
                    currentBucketExpenses: curTotals.expenses,
                    currentBucketNetFlow: curTotals.income - curTotals.expenses,
                    previousBucketIncome: prevTotals.income,
                    previousBucketExpenses: prevTotals.expenses,
                    previousBucketNetFlow: prevTotals.income - prevTotals.expenses
                )
                Self.logger.debug("🔧 [InsightsVM] Gran .\(gran.rawValue, privacy: .public) — \(result.insights.count) insights, \(pts.count) pts")
            }

            guard !Task.isCancelled else { return }

            let totalDur = totalStart.duration(to: .now)
            let totalMs = Int(totalDur.components.seconds * 1000) + Int(totalDur.components.attoseconds / 1_000_000_000_000_000)

            // Hop back to MainActor for the final UI write.
            // Use self.currentGranularity (not the captured `priorityGranularity`) so that if the
            // user switched granularity while the background task was running, we show the right data.
            let finalInsights = newInsights
            let finalPoints   = newPoints
            let finalTotals   = newTotals
            let finalOverviews = newOverviews
            await MainActor.run { [weak self] in
                guard let self, self.computeGeneration == myGen else { return }
                self.precomputedInsights.merge(finalInsights) { _, new in new }
                self.precomputedPeriodPoints.merge(finalPoints) { _, new in new }
                self.precomputedTotals.merge(finalTotals) { _, new in new }
                self.precomputedOverviews.merge(finalOverviews) { _, new in new }
                // (healthScore published in the phase-1 write — needs only .month data)
                // All granularities are now cached — mark the recompute finished so subsequent
                // granularity switches read the cache synchronously instead of waiting.
                self.recomputeTask = nil
                self.applyPrecomputed(for: self.currentGranularity)
                Self.logger.debug("🔧 [InsightsVM] Background recompute END — total \(totalMs)ms — UI updated for .\(self.currentGranularity.rawValue, privacy: .public)")

                // Insight signal notifications (audit 2026-07): diff the fresh .month
                // insights against the alert history — new critical/warning signals
                // fire a local push (7-day dedup + 5/week cap in InsightSignalService).
                if let monthInsights = finalInsights[.month] {
                    // Decided here, on the main actor at the pass's final write: a format change
                    // after it hands the rewrite to the next pass instead.
                    let rewritesPending = self.takesPendingSignalRewrite(generation: myGen)
                    let audible = AttentionDismissals.shared.audible(
                        monthInsights, categories: categoriesSnapshot, series: recurringSnapshot, baseCurrency: currency
                    )
                    Task {
                        await InsightSignalService.shared.processInsights(audible, rewritingPending: rewritesPending)
                    }
                }
                // Weekly digest (Phase D): refresh the push on the first day of the week, 09:00,
                // from the freshly computed week buckets.
                if let weekPoints = finalPoints[.week] {
                    let digestCurrency = self.baseCurrency
                    Task { await WeeklyDigestScheduler.shared.reschedule(weekPoints: weekPoints, baseCurrency: digestCurrency) }
                }
                // Ten writes first: the same signals and last week's summary as messages in
                // the assistant (AssistantInbox), whether or not pushes are allowed.
                if AssistantAvailability.isAvailable {
                    let now = Date()
                    AssistantInbox.shared.post(self.assistantNotices(now: now), now: now)
                }
            }
        }
    }

    /// Applies precomputed data for the given granularity to observable properties.
    ///
    /// `withTransaction(animation: nil)` suppresses implicit animations for all callers:
    ///   - `currentGranularity.didSet` (granularity switch cache HIT)
    ///   - `onAppear()` (back-navigation cache HIT)
    ///   - `loadInsightsBackground()` MainActor writes
    ///
    /// Views with explicit `.animation(_:value:)` modifiers (e.g. ContentRevealModifier's
    /// opacity transition) override this transaction for their specific tracked value — their
    /// animations fire normally. Only background implicit transitions are suppressed.
    /// An insight as the last pass computed it for a granularity, shown or not (Ten's
    /// `get_net_worth` reads net worth's months).
    func precomputedInsight(id: String, granularity: InsightGranularity) -> Insight? {
        precomputedInsights[granularity]?.first { $0.id == id }
    }

    /// Ten's messages from the last pass (AssistantInbox): the `.month` signals and last week's
    /// summary. The pass posts them; a format change rewrites the kept ones with them.
    func assistantNotices(now: Date) -> [AssistantNotice] {
        var notices = AssistantNotices.signals(from: precomputedInsights[.month] ?? [], now: now)
        if let weekPoints = precomputedPeriodPoints[.week],
           let digest = AssistantNotices.digest(weekPoints: weekPoints, baseCurrency: baseCurrency, now: now) {
            notices.append(digest)
        }
        return notices
    }

    private func applyPrecomputed(for granularity: InsightGranularity) {
        // Don't apply a granularity that isn't computed yet — that would flash empty cards
        // (or leave the previous granularity's data in place). Keep showing loading; the
        // in-flight recompute re-applies the current granularity when it lands.
        guard let granInsights = precomputedInsights[granularity] else {
            isLoading = true
            return
        }
        withTransaction(SwiftUI.Transaction(animation: nil)) {
            insights         = granInsights
            // The month's are computed after the shown period's: until then the last ones stay.
            if let month = precomputedInsights[.month] {
                steadyInsights = month
            } else if steadyInsights.isEmpty {
                steadyInsights = granInsights
            }
            overview         = precomputedOverviews[granularity]
            if let months = precomputedPeriodPoints[.month] { monthPoints = months }
            periodDataPoints = precomputedPeriodPoints[granularity] ?? []
            let totals       = precomputedTotals[granularity]
            totalIncome      = totals?.income   ?? 0
            totalExpenses    = totals?.expenses ?? 0
            netFlow          = totals?.netFlow  ?? 0
            currentBucketIncome   = totals?.currentBucketIncome   ?? 0
            currentBucketExpenses = totals?.currentBucketExpenses ?? 0
            currentBucketNetFlow  = totals?.currentBucketNetFlow  ?? 0
            previousBucketIncome   = totals?.previousBucketIncome   ?? 0
            previousBucketExpenses = totals?.previousBucketExpenses ?? 0
            previousBucketNetFlow  = totals?.previousBucketNetFlow  ?? 0
            currentBucketLabel = granularity.currentBucketLabel()
            availableBalance   = pendingAvailableBalance
            isLoading        = false
            hasComputed      = true
        }
    }

    /// Returns the totals for the period point whose `key` matches.
    /// Key-based lookup is robust across all granularities (including `.allTime`
    /// whose key is "all" with `periodStart = .distantPast` — date filtering would
    /// miss it). Same convention used elsewhere via `granularity.currentPeriodKey`.
    private nonisolated static func bucketTotals(
        in points: [PeriodDataPoint],
        forKey key: String
    ) -> (income: Double, expenses: Double) {
        guard let p = points.first(where: { $0.key == key }) else { return (0, 0) }
        return (p.income, p.expenses)
    }

    /// Captures a snapshot of account balances on MainActor for safe use on background thread.
    private func makeBalanceSnapshot() -> [String: Double] {
        var snapshot = [String: Double]()
        snapshot.reserveCapacity(transactionStore.accounts.count)
        for account in transactionStore.accounts {
            snapshot[account.id] = transactionsViewModel.calculateTransactionsBalance(for: account.id)
        }
        return snapshot
    }

    // MARK: - Legacy loadInsights

    /// Backward-compatible bridge: converts TimeFilter preset to InsightGranularity.
    func loadInsights(timeFilter: TimeFilter) {
        currentTimeFilter = timeFilter
        switch timeFilter.preset {
        case .today, .yesterday, .thisWeek, .last30Days:
            switchGranularity(.week)
        case .thisMonth, .lastMonth:
            switchGranularity(.month)
        case .thisYear, .lastYear:
            switchGranularity(.year)
        case .allTime, .custom:
            switchGranularity(.month)
        }
    }

    func refreshInsights(timeFilter: TimeFilter) {
        currentTimeFilter = timeFilter
        refreshInsights()
    }
}
