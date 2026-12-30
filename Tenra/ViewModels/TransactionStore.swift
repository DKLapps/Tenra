//
//  TransactionStore.swift
//  Tenra
//
//  Created on 2026-02-05
//
//  Unified store for all transaction operations.
//  Pattern: Event Sourcing + Single Source of Truth + LRU Cache
//

import Foundation
import CoreData
import Observation
import OSLog

private let logger = Logger(subsystem: "Tenra", category: "TransactionStore")

/// Errors that can occur during transaction operations
enum TransactionStoreError: LocalizedError {
    case invalidAmount
    case accountNotFound
    case targetAccountNotFound
    case categoryNotFound
    case transactionNotFound
    case idMismatch
    case cannotRemoveRecurring
    case cannotDeleteDepositInterest
    case persistenceFailed(Error)

    case seriesNotFound
    case invalidSeriesData
    case invalidStartDate

    var errorDescription: String? {
        switch self {
        case .invalidAmount:
            return String(localized: "error.transaction.invalidAmount", defaultValue: "Invalid amount")
        case .accountNotFound:
            return String(localized: "error.transaction.accountNotFound", defaultValue: "Account not found")
        case .targetAccountNotFound:
            return String(localized: "error.transaction.targetAccountNotFound", defaultValue: "Target account not found")
        case .categoryNotFound:
            return String(localized: "error.transaction.categoryNotFound", defaultValue: "Category not found")
        case .transactionNotFound:
            return String(localized: "error.transaction.notFound", defaultValue: "Transaction not found")
        case .idMismatch:
            return String(localized: "error.transaction.idMismatch", defaultValue: "Transaction ID mismatch")
        case .cannotRemoveRecurring:
            return String(localized: "error.transaction.cannotRemoveRecurring", defaultValue: "Cannot remove recurring series")
        case .cannotDeleteDepositInterest:
            return String(localized: "error.transaction.cannotDeleteDepositInterest", defaultValue: "Cannot delete deposit interest")
        case .persistenceFailed(let error):
            return String(localized: "error.transaction.persistenceFailed", defaultValue: "Failed to save: \(error.localizedDescription)")

        case .seriesNotFound:
            return String(localized: "error.recurring.seriesNotFound", defaultValue: "Recurring series not found")
        case .invalidSeriesData:
            return String(localized: "error.recurring.invalidData", defaultValue: "Invalid recurring series data")
        case .invalidStartDate:
            return String(localized: "error.recurring.invalidStartDate", defaultValue: "Invalid start date format")
        }
    }
}

/// Single Source of Truth for all transaction data
/// All transaction operations (add/update/delete/transfer) go through this store
/// Modernized with @Observable macro for better performance and less boilerplate
@Observable
@MainActor
final class TransactionStore {
    // MARK: - Observable State (Single Source of Truth)

    /// All transactions - THE ONLY source of transaction data
    var transactions: [Transaction] = []

    /// Lightweight Observable mirror of `transactions.count`.
    /// Views that only need to react to "did the count change" (e.g. `summaryTrigger`,
    /// empty-state checks) should observe this instead of reading `transactions.count`
    /// — that read subscribes the surrounding body to the entire 19k-element array,
    /// causing a full body re-eval every time any transaction is added/updated/deleted.
    private(set) var transactionsCount: Int = 0

    /// Pre-maintained set of transaction IDs for O(1) lookups (avoids O(N) Set construction)
    @ObservationIgnored internal var transactionIdSet: Set<String> = []

    /// Pre-maintained id → Transaction map, maintained alongside `transactions` array.
    /// Lets hot-path operations (update/delete/edit) skip the O(N) `.first(where:)` scan
    /// across 19k transactions. Sync rule: every mutation in `updateState()` MUST update
    /// both `transactions` and `transactionById` together.
    @ObservationIgnored private(set) var transactionById: [String: Transaction] = [:]

    /// Pre-maintained id → Account map, maintained alongside the `accounts` array.
    /// Replaces the pervasive `accounts.first(where: { $0.id == … })` linear scans in
    /// validation, transfers, balance recalculation, and recurring generation.
    /// Sync rule: every mutation of `accounts` (add/update/delete/reorder/load) MUST
    /// call `rebuildAccountById()` immediately after.
    @ObservationIgnored private(set) var accountById: [String: Account] = [:]

    /// Per-account transaction index, maintained incrementally by `apply()`.
    /// Lets `AccountRankingService.rankAccounts` skip the O(N) pre-grouping pass.
    /// Account id → transaction ids; transfers appear under both `accountId` and
    /// `targetAccountId`. Storage is id-only — read `transactionsByAccount` for values.
    @ObservationIgnored private(set) var transactionIdsByAccount: [String: [String]] = [:]

    /// Value-resolving view over `transactionIdsByAccount`. Keeps the historical
    /// `store.transactionsByAccount[id] ?? []` read shape while the storage holds ids
    /// only — see `TransactionIndex` for the memory rationale.
    var transactionsByAccount: TransactionIndex {
        TransactionIndex(ids: transactionIdsByAccount, byId: transactionById)
    }

    /// Bumps on every `apply()` call. Consumers (e.g. AccountsViewModel suggestion cache)
    /// use it as a cache key to detect when invalidation is needed without observing every
    /// transaction property. Also bumps for recurring-series events because those mutate
    /// generated transactions through `bulkAdded`, but we keep one counter for simplicity.
    @ObservationIgnored private(set) var mutationVersion: Int = 0

    /// Bumps on every `accounts` mutation (load/add/update/delete/reorder). Used by
    /// AccountsViewModel to invalidate cached filtered slices (regular/deposit/loan)
    /// without observing the whole `accounts` array.
    @ObservationIgnored private(set) var accountsMutationVersion: Int = 0

    /// Bumps every time the FX-rate cache changes (prewarm finishes, manual
    /// refresh, disk-restore on launch). Aggregator views that compute
    /// equivalents via `CurrencyConverter.convertSync` read this in their
    /// body so SwiftUI re-renders them once rates arrive. Mutated by
    /// `AppCoordinator` after `CurrencyConverter.prewarm()`.
    private(set) var currencyRatesVersion: Int = 0

    /// Force-bump the version to trigger re-render of views that observe it.
    /// Called from `AppCoordinator` after currency prewarm completes.
    ///
    /// If any aggregate bucket was filled while the FX-rate cache was cold
    /// (`aggregatesAreFXStale == true`), rebuild the category and account aggregates
    /// now that rates are available. The rebuild runs off the main actor
    /// (`rebuildRealizedAggregates()`) and lands a moment later with its own
    /// `categoriesMutationVersion` bump; it used to run here, on the main actor, and froze
    /// the UI for 0.6–0.9 s on every rate update while some rate was still missing.
    ///
    /// - Returns: `true` if a rebuild of cold-cache aggregates was started.
    ///   The caller must then also recalculate balances — cached balances for
    ///   cross-currency accounts were likewise computed at the cold rate and the
    ///   balance cache does not heal itself (cache audit #1).
    @discardableResult
    func bumpCurrencyRatesVersion() -> Bool {
        currencyRatesVersion &+= 1
        guard aggregatesAreFXStale else { return false }
        // The rebuild sets the flag again from its own conversions. Clearing it now keeps
        // a burst of rate updates from each requesting a rebuild: one that is running
        // already reruns when it sees `currencyRatesVersion` moved under it.
        aggregatesAreFXStale = false
        Task { [weak self] in
            await self?.rebuildRealizedAggregates()
        }
        return true
    }

    /// All accounts - managed alongside transactions for balance updates
    var accounts: [Account] = []

    /// All categories - needed for validation
    var categories: [CustomCategory] = []

    // MARK: - Subcategory Data

    /// All subcategories - managed alongside categories
    var subcategories: [Subcategory] = []

    /// Links between categories and subcategories
    var categorySubcategoryLinks: [CategorySubcategoryLink] = []

    /// Links between transactions and subcategories
    var transactionSubcategoryLinks: [TransactionSubcategoryLink] = []

    // MARK: - Category Indexes (O(1) lookups)
    // Mirror the `transactionsByAccount` pattern: maintained incrementally inside
    // `updateState(_:)` and the CategoryCRUD funnel so every View can ask
    // "give me X for category Y" in constant time.

    /// O(1) category-by-id lookup — eliminates `customCategories.first(where:)` linear scans.
    /// Sync rule: every mutation of `categories` MUST keep `categoryById` in sync.
    @ObservationIgnored var categoryById: [String: CustomCategory] = [:]

    /// Case-folded name → category id. Lets style/icon/color resolvers find a custom
    /// category by name in O(1) without scanning the array with lowercased() per call.
    @ObservationIgnored var categoryIdByName: [String: String] = [:]

    /// Per-category-name transaction index — mirrors `transactionsByAccount`.
    /// Lets CategoryDetailView skip the O(N_tx) filter when fetching its history,
    /// and lets aggregate rebuilds run as O(M) where M is the category's own size.
    /// Includes both expense and income transactions; consumers filter by type if needed.
    @ObservationIgnored var transactionIdsByCategoryName: [String: [String]] = [:]

    /// Value-resolving view over `transactionIdsByCategoryName`.
    var transactionsByCategoryName: TransactionIndex {
        TransactionIndex(ids: transactionIdsByCategoryName, byId: transactionById)
    }

    /// Pre-aggregated category spending, keyed by `CategoryAggregate.makeId(...)`.
    /// 4 granularities per category: daily (last ~90 days) / monthly / yearly / all-time.
    /// Base currency only — conversion happens at apply-time, never at read-time.
    /// See CLAUDE.md ⚠️ #6 — DO NOT use `Transaction.convertedAmount` as a base-currency proxy.
    @ObservationIgnored var categoryAggregatesByKey: [String: CategoryAggregate] = [:]

    /// The accounts `categoryAggregatesByKey` leaves out, those outside the total balance
    /// (CountedMoney). The deltas use it, not the accounts as they are now: until the rebuild
    /// that follows a change of the toggle lands, a removed row takes out what was put in.
    @ObservationIgnored var categoryAggregatesCounted = CountedMoney(accounts: [])

    /// True when at least one tx was added to aggregates while the FX-rate cache was cold.
    /// Cleared after `reconcileCategoryAggregatesForFX()` runs on the next `bumpCurrencyRatesVersion()`.
    @ObservationIgnored internal var aggregatesAreFXStale: Bool = false

    /// Bumps on every `categories` mutation (add/update/delete/rename/reorder). Used by Views
    /// as a cheap scalar Observable cache key — subscribing to this instead of the entire
    /// `categories` array prevents body re-eval on unrelated transaction mutations.
    var categoriesMutationVersion: Int = 0

    // MARK: - Subcategory Indexes (O(1) lookups)

    /// O(1) subcategory-by-id lookup.
    @ObservationIgnored var subcategoryById: [String: Subcategory] = [:]

    /// Ordered subcategory ids per category, sorted by `CategorySubcategoryLink.sortOrder`.
    @ObservationIgnored var subcategoryIdsByCategoryId: [String: [String]] = [:]

    /// Subcategory ids linked to a given transaction.
    @ObservationIgnored var subcategoryIdsByTransactionId: [String: [String]] = [:]

    /// O(1) usage count per subcategory — pre-maintained on every tx-subcategory link mutation.
    @ObservationIgnored var subcategoryUsageCountById: [String: Int] = [:]

    /// O(1) last-used date per subcategory — pre-maintained on tx mutations.
    /// `Date.distantPast` if no linked transactions are known yet.
    @ObservationIgnored var subcategoryLastUsedById: [String: Date] = [:]

    /// Bumps on every subcategory or link mutation. Use as a `.task(id:)` trigger.
    var subcategoriesMutationVersion: Int = 0

    // MARK: - Series / Date / Account Aggregate Indexes (O(1) lookups)
    // Same pattern as the category indexes above. See docs/domains/transactions.md
    // for the full read/write contract.

    /// Pre-built **date-string** → parsed Date map.
    ///
    /// Keyed by `tx.date`, NOT `tx.id`: 19k transactions span only ~1.8k distinct dates,
    /// so an id-keyed map did ~10× the parses and held ~10× the entries (~1.7 MB vs
    /// ~0.2 MB) for identical information. `InsightsService.PreAggregatedData.txDateMap`
    /// already used this scheme; the store now matches it.
    ///
    /// ⚠️ Entries are **never removed on transaction delete** — several transactions share
    /// a date, so evicting on one tx's removal would corrupt lookups for its siblings. The
    /// map is bounded by the number of distinct dates the process has seen (a few thousand
    /// after years of use) and is rebuilt from scratch on every cold load, so unbounded
    /// growth is not a concern.
    @ObservationIgnored var parsedDateByDateString: [String: Date] = [:]

    /// Per-recurring-series transaction index. Mirrors `transactionsByAccount`/
    /// `transactionsByCategoryName`. Used by SubscriptionEditView, SubscriptionDetailView,
    /// and any "show me linked payments" UI path. Replaces the
    /// `transactions.filter { $0.recurringSeriesId == X }` full scan.
    @ObservationIgnored var transactionIdsBySeriesId: [String: [String]] = [:]

    /// Value-resolving view over `transactionIdsBySeriesId`.
    var transactionsBySeriesId: TransactionIndex {
        TransactionIndex(ids: transactionIdsBySeriesId, byId: transactionById)
    }

    /// Pre-aggregated income/expense/count per account. Mirrors
    /// `categoryAggregatesByKey` for the account domain — patched on every tx mutation
    /// in `accountAggregatesApplyDelta`. Drives AccountDetailView reads in O(1).
    /// All amounts are in the OWNING account's currency, not base currency — accounts
    /// can have heterogeneous currencies and each detail view shows its own currency.
    @ObservationIgnored var accountAggregatesByAccountId: [String: AccountAggregates] = [:]

    // MARK: - Dependencies

    @ObservationIgnored internal let repository: DataRepositoryProtocol
    @ObservationIgnored internal let cache: UnifiedTransactionCache

    // ✅ REFACTORED: Balance coordinator is now REQUIRED (not optional)
    // This ensures balance updates always occur, no silent failures.
    // Internal for TransactionStore+LoanPayments (a deleted payment moves its loan's balance).
    @ObservationIgnored internal let balanceCoordinator: BalanceCoordinator

    @ObservationIgnored internal let recurringStore: RecurringStore

    // MARK: - Recurring Forwarders
    // Extensions and callers use these to access RecurringStore state without knowing the indirection.
    var recurringSeries: [RecurringSeries] { recurringStore.recurringSeries }
    /// O(1) recurring series lookup. Forwarded from RecurringStore so callers don't
    /// need to know about the indirection. Used by TransactionCard, TransactionStore+Recurring,
    /// and views that resolve a series from a transaction's `recurringSeriesId`.
    var seriesById: [String: RecurringSeries] { recurringStore.seriesById }
    var recurringOccurrences: [RecurringOccurrence] { recurringStore.recurringOccurrences }
    internal var recurringGenerator: RecurringTransactionGenerator { recurringStore.recurringGenerator }
    internal var recurringValidator: RecurringValidationService { recurringStore.recurringValidator }

    // Settings
    internal var baseCurrency: String = "KZT"

    // Import mode flag - when true, persistence is deferred until finishImport()
    var isImporting: Bool = false

    // True once loadData() has populated the full transaction set. The two-phase startup
    // loads `accounts` (fast path) well before `transactions` (full load), so this gates the
    // once-per-day ledger maturation against running while `transactions` is still empty.
    @ObservationIgnored var hasCompletedInitialLoad: Bool = false

    // MARK: Load window (see TransactionStore+LoadMerge.swift)

    /// True once the fast path (or a full load) put every account and category in memory.
    @ObservationIgnored var hasLoadedAccountsAndCategories: Bool = false
    /// True while `loadData` runs: it will replace memory with what it fetched.
    @ObservationIgnored var isLoadInFlight: Bool = false
    /// Rows changed while a load could still overwrite memory; the load merges them.
    @ObservationIgnored var loadJournal = LoadJournal()
    /// Whole-table saves held because memory did not hold the whole table yet.
    @ObservationIgnored var heldWholeTableSaves: Set<WholeTable> = []
    /// Callers of `waitForLoadInFlight()`, resumed when the load lands.
    @ObservationIgnored var loadWaiters: [CheckedContinuation<Void, Never>] = []
    /// True while a load assigns what it fetched: that is not a change to record.
    @ObservationIgnored var isAssigningLoadedRows: Bool = false

    // Debounce task for coalescing rapid mutations into single sync
    private var syncDebounceTask: Task<Void, Never>?

    /// Returns once the debounced sync the last mutation scheduled has run (and any scheduled
    /// while waiting). Tests: the sync invalidates the insights, so one still pending from a
    /// test's setup wipes what the test computes after it.
    func waitForPendingSync() async {
        while let task = syncDebounceTask {
            await task.value
            if syncDebounceTask == task { return }
        }
    }

    // Debounce task for category-aggregate persistence. Coalesces a burst of
    // tx mutations (e.g. CSV import, recurring generation) into one CoreData
    // save instead of one per delta.
    @ObservationIgnored internal var aggregatePersistDebounceTask: Task<Void, Never>?

    // Debounce tasks for subcategory link tables. The transaction edit screen
    // commits a Set<String> of subcategory ids on every keystroke, which used
    // to write the entire link table each time. Both maps coalesce now.
    @ObservationIgnored internal var categorySubcategoryLinksPersistTask: Task<Void, Never>?
    @ObservationIgnored internal var transactionSubcategoryLinksPersistTask: Task<Void, Never>?

    /// Debounced AccountAggregateEntity persistence — same 500ms pattern as
    /// `aggregatePersistDebounceTask` for categories. Coalesces a burst of
    /// account aggregate patches into one CoreData write.
    @ObservationIgnored internal var accountAggregatePersistTask: Task<Void, Never>?

    /// Debounced accounts save after deleted loan payments rolled their loans back
    /// (TransactionStore+LoanPayments): one save per burst, after the account delete that
    /// often follows it, instead of one per deleted row racing it.
    @ObservationIgnored internal var loanRollbackPersistTask: Task<Void, Never>?

    /// Accounts deleted together with the rows of the `.bulkDeleted` being applied
    /// (`deleteTransactionsInBulk(_:deletingAccountIds:)`): payments to such a loan may go
    /// in the bulk, the loan goes right after. Read only by `updateStateForBulkDelete`'s
    /// assert; set just before the event, with no suspension point in between.
    @ObservationIgnored internal var accountsDeletedWithBulkRows: Set<String> = []

    // Lifecycle observer token for cleanup in deinit
    @ObservationIgnored private var lifecycleObserver: NSObjectProtocol?
    @ObservationIgnored private var resignActiveObserver: NSObjectProtocol?

    // Reentrancy guard: prevents concurrent extendAllActiveSeriesHorizons() calls
    // (loadData + applicationDidBecomeActive can race on startup)
    @ObservationIgnored internal var isExtendingHorizons = false

    /// The running off-main rebuild of the realized aggregates, if any. Requests made
    /// while it runs join it (TransactionStore+RealizedAggregates).
    @ObservationIgnored internal var realizedAggregatesRebuildTask: Task<Void, Never>?

    /// Bumps on every wholesale write of `categoryAggregatesByKey` /
    /// `accountAggregatesByAccountId` (rebuilds, seeds, rename re-keying, category drops).
    /// Part of `RealizedAggregatesStamp`: an off-main rebuild that ran across such a
    /// write is recomputed instead of overwriting it.
    @ObservationIgnored internal var aggregateMapsGeneration: Int = 0

    /// The running `recalculateLedgerIfDayChanged` pass, if any. Callers arriving while
    /// it runs wait for it and then re-check the day key, so one day is folded in once.
    @ObservationIgnored private var ledgerRecalcTask: Task<Bool, Never>?

    // Coordinator for syncing changes to ViewModels (with @Observable we need manual sync)
    @ObservationIgnored weak var coordinator: AppCoordinator?

    /// Every transaction added, once it is applied: one for `add`, the new ones of a batch. Set
    /// by AppCoordinator for the spending reminder (SpendingReminder.noteRecorded), so a record
    /// made by a background intent counts as one made in the app.
    @ObservationIgnored var onRecorded: (([Transaction]) -> Void)?

    /// The person's own records for Ten's record streak (TenWardrobeStore.noteRecords): what
    /// `onRecorded` gets, minus rows an import adds (a CSV while `isImporting`, a statement while
    /// `isCommittingImport`): an import is never a day's record (plan-ten-gamification §7.1).
    @ObservationIgnored var onOwnRecords: (([Transaction]) -> Void)?

    /// Set by ImportCommitter while it adds a statement's rows one by one.
    @ObservationIgnored var isCommittingImport = false

    /// Every recurring series created (a subscription, a regular payment): the person recorded
    /// something today even when its first occurrence is not due yet. Set by AppCoordinator for
    /// the spending reminder (SpendingReminder.noteSeriesCreated).
    @ObservationIgnored var onSeriesCreated: ((RecurringSeries) -> Void)?

    // MARK: - Initialization

    init(
        repository: DataRepositoryProtocol,
        balanceCoordinator: BalanceCoordinator,
        recurringStore: RecurringStore,
        cacheCapacity: Int = 1000
    ) {
        self.repository = repository
        self.balanceCoordinator = balanceCoordinator
        self.recurringStore = recurringStore
        self.cache = UnifiedTransactionCache(capacity: cacheCapacity)

        // Series and occurrences follow the same load-window rules as the store's tables.
        recurringStore.isProvisional = { [weak self] in self?.isLoadProvisional ?? false }
        recurringStore.holdsCompleteTables = { [weak self] in self?.holdsCompleteTable(.recurring) ?? false }

        // Setup notification observer for app lifecycle
        setupNotificationObservers()
    }

    deinit {
        if let observer = lifecycleObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func setupNotificationObservers() {
        lifecycleObserver = NotificationCenter.default.addObserver(
            forName: .applicationDidBecomeActive,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Explicit @MainActor: the enclosing closure is nonisolated (NotificationCenter
            // hands it back on the posting thread), so `self.accounts` needs the hop.
            Task { @MainActor in
                guard let self else { return }
                // Skip if data hasn't been loaded yet — loadData() will extend horizons itself
                guard !self.accounts.isEmpty else { return }
                await self.rescheduleSubscriptionNotifications()
                // Extend recurring horizons: any series whose future occurrence date has
                // arrived (or was never generated) gets a new next occurrence added.
                await self.extendAllActiveSeriesHorizons()
                // If the day rolled over while backgrounded, fold any now-matured
                // future transactions into realized balances/aggregates.
                await self.recalculateLedgerIfDayChanged()
            }
        }

        // Flush debounced aggregate persists before the app may be suspended/killed, so a
        // kill within the 500ms debounce window can't drop the latest category/account
        // aggregate write (which would otherwise read stale on the next cold launch).
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: .applicationWillResignActive,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.flushAggregatePersist()
                await self.flushAccountAggregatePersist()
            }
        }
    }

    /// The next-charge reminders of every active subscription, built again (on activation, and
    /// after a format change so their amounts read in the new format).
    func rescheduleSubscriptionNotifications() async {
        let activeSubscriptions = subscriptions.filter { $0.subscriptionStatus == .active && $0.isActive }
        await SubscriptionNotificationScheduler.shared.rescheduleAllActiveSubscriptions(subscriptions: activeSubscriptions)
    }

    // MARK: - Data Loading

    /// Load initial data from repository.
    /// All CoreData fetches run on a background thread via Task.detached.
    /// MainActor is NOT blocked -- it awaits the background result.
    /// All transactions are loaded into memory (no window limit).
    /// 19k transactions x ~400 bytes = 7.6 MB -- a single source of truth.
    ///
    /// Changes made in memory while the load runs (or, for the first load, since launch)
    /// are folded into what it fetched instead of being overwritten, and whole-table saves
    /// held until now run once it lands. See TransactionStore+LoadMerge.swift.
    func loadData() async throws {
        // One load at a time: a second one (a restore while the launch load runs) waits.
        while isLoadInFlight {
            await waitForLoadInFlight()
        }
        isLoadInFlight = true

        // Capture repository before leaving @MainActor — it's a constant (@ObservationIgnored let).
        let repo = self.repository

        // Run ALL repository reads in parallel on background threads.
        // Each repository call creates its own newBackgroundContext() and is fully
        // isolated, so concurrent reads share only the persistent store coordinator
        // (SQLite reads parallelize fine with WAL mode). The 19k-transaction fetch
        // dominates wall time; running it alongside the 7 small fetches turns total
        // load time into ~max(individual fetches) instead of sum.
        async let txs        = Task.detached(priority: .userInitiated) { repo.loadTransactions(dateRange: nil) }.value
        async let accs       = Task.detached(priority: .userInitiated) { repo.loadAccounts() }.value
        async let cats       = Task.detached(priority: .userInitiated) { repo.loadCategories() }.value
        async let subs       = Task.detached(priority: .userInitiated) { repo.loadSubcategories() }.value
        async let catLinks   = Task.detached(priority: .userInitiated) { repo.loadCategorySubcategoryLinks() }.value
        async let txLinks    = Task.detached(priority: .userInitiated) { repo.loadTransactionSubcategoryLinks() }.value
        async let series     = Task.detached(priority: .userInitiated) { repo.loadRecurringSeries() }.value
        async let occurrences = Task.detached(priority: .userInitiated) { repo.loadRecurringOccurrences() }.value
        // Cold-load pre-aggregated CategoryAggregateEntity rows. Empty on a
        // fresh install / schema migration — handled below by a one-shot rebuild.
        async let aggregates = Task.detached(priority: .userInitiated) { repo.loadAggregates(year: nil, month: nil, limit: nil) }.value
        // Warm-start AccountAggregateEntity rows (Schema v9+). Same fallback.
        async let accountAggregates = Task.detached(priority: .userInitiated) { repo.loadAccountAggregates() }.value

        let (loadedTxs, loadedAccs, loadedCats, loadedSubs, loadedCatLinks, loadedTxLinks, loadedSeries, loadedOcc, loadedAggregates, loadedAccountAggregates) =
            await (txs, accs, cats, subs, catLinks, txLinks, series, occurrences, aggregates, accountAggregates)

        // Fold memory's changes into the fetched rows, then build every pure value-indexed
        // structure from the result off the main actor in one pass. Previously this lived
        // as 5+ separate sweeps over `loadedTxs` on MainActor (Set, Dictionary,
        // rebuildAccountIndex, rebuildAllSubcategoryIndexes, rebuildSeriesAndDateIndexes,
        // transactionsByCategoryName loop) and ran in parallel with the home screen's reveal
        // animation — see TransactionStore+LoadSnapshot.swift.
        //
        // The build is an await, so the user can change something meanwhile: when the
        // journal moved, merge and build again. The third attempt builds synchronously, so
        // nothing can overtake it (a fallback for a burst of changes, not the common path).
        var rows: MergedLoadRows
        var orderedAccounts: [Account]
        var orderedCategories: [CustomCategory]
        var mergedTransactions: [Transaction]
        var snapshot: LoadedIndexSnapshot
        var needsColdStartCategoryAggregates: Bool
        var needsColdStartAccountAggregates: Bool
        var attempt = 0
        var settled = false
        repeat {
            let journalVersion = loadJournal.version
            rows = mergeProvisionalChanges(
                accounts: loadedAccs,
                categories: loadedCats,
                subcategories: loadedSubs,
                categorySubcategoryLinks: loadedCatLinks,
                transactionSubcategoryLinks: loadedTxLinks
            )

            // Prune any order keys for accounts that no longer exist (M-13): the order
            // map (UserDefaults) and accounts (CoreData) can drift, e.g. an account
            // deleted while importing skips removeOrder. Reconcile against the
            // authoritative merged set before applying.
            AccountOrderManager.shared.reconcile(withAccountIds: Set(rows.accounts.map { $0.id }))
            CategoryOrderManager.shared.reconcile(withCategoryIds: Set(rows.categories.map { $0.id }))
            orderedAccounts = AccountOrderManager.shared.applyOrders(to: rows.accounts)
            orderedCategories = CategoryOrderManager.shared.applyOrders(to: rows.categories)

            // Capture MainActor-bound state once, before detaching.
            let currentBaseCurrency = self.baseCurrency
            var accountsCurrencyById: [String: String] = [:]
            accountsCurrencyById.reserveCapacity(orderedAccounts.count)
            for acc in orderedAccounts { accountsCurrencyById[acc.id] = acc.currency }
            // Persisted aggregates do not include transactions changed in memory since
            // launch: rebuild them from the merged transactions instead.
            let transactionsChanged = !rows.transactionChanges.isEmpty
            needsColdStartCategoryAggregates = loadedAggregates.isEmpty || transactionsChanged
            // Also rebuilt once when they were saved under an older valuation rule.
            needsColdStartAccountAggregates = loadedAccountAggregates.isEmpty || transactionsChanged
                || !Self.persistedAccountAggregatesFollowCurrentRule

            // When CoreData has no warm-start aggregates (first launch / schema migration),
            // the cold rebuild of `categoryAggregatesByKey` + `accountAggregatesByAccountId`
            // is also done inside the detached task. Those rebuilds depend on
            // `baseCurrency` + per-account currency + FX cache — all captured above
            // as Sendable values; `CurrencyConverter.convertSync` is actor-safe.
            let transactionChanges = rows.transactionChanges
            let changedTransactions = rows.changedTransactions
            let subcategoriesForBuild = rows.subcategories
            let categoryLinksForBuild = rows.categorySubcategoryLinks
            let transactionLinksForBuild = rows.transactionSubcategoryLinks
            let categoriesForBuild = orderedCategories
            let coldCategories = needsColdStartCategoryAggregates
            let coldAccounts = needsColdStartAccountAggregates
            let currencies = accountsCurrencyById
            let counted = CountedMoney(accounts: orderedAccounts)
            let built: (transactions: [Transaction], snapshot: LoadedIndexSnapshot)
            if attempt < 2 {
                built = await Task.detached(priority: .userInitiated) {
                    Self.mergeAndBuildLoadSnapshot(
                        loadedTransactions: loadedTxs,
                        transactionChanges: transactionChanges,
                        changedTransactions: changedTransactions,
                        categories: categoriesForBuild,
                        subcategories: subcategoriesForBuild,
                        categorySubcategoryLinks: categoryLinksForBuild,
                        transactionSubcategoryLinks: transactionLinksForBuild,
                        baseCurrency: currentBaseCurrency,
                        accountsCurrencyById: currencies,
                        counted: counted,
                        needsColdStartCategoryAggregates: coldCategories,
                        persistedCategoryAggregates: loadedAggregates,
                        needsColdStartAccountAggregates: coldAccounts
                    )
                }.value
            } else {
                built = Self.mergeAndBuildLoadSnapshot(
                    loadedTransactions: loadedTxs,
                    transactionChanges: transactionChanges,
                    changedTransactions: changedTransactions,
                    categories: categoriesForBuild,
                    subcategories: subcategoriesForBuild,
                    categorySubcategoryLinks: categoryLinksForBuild,
                    transactionSubcategoryLinks: transactionLinksForBuild,
                    baseCurrency: currentBaseCurrency,
                    accountsCurrencyById: currencies,
                    counted: counted,
                    needsColdStartCategoryAggregates: coldCategories,
                    persistedCategoryAggregates: loadedAggregates,
                    needsColdStartAccountAggregates: coldAccounts
                )
            }
            mergedTransactions = built.transactions
            snapshot = built.snapshot
            attempt += 1
            settled = loadJournal.version == journalVersion
        } while !settled

        // Back on @MainActor — only assignments now, no per-tx loops.
        isAssigningLoadedRows = true
        accounts = orderedAccounts
        rebuildAccountById()  // O(N_accounts), tiny
        isAssigningLoadedRows = false
        transactions = mergedTransactions
        transactionsCount = mergedTransactions.count
        transactionIdSet = snapshot.transactionIdSet
        transactionById = snapshot.transactionById
        transactionIdsByAccount = snapshot.transactionIdsByAccount
        categories = orderedCategories
        subcategories = rows.subcategories
        categorySubcategoryLinks = rows.categorySubcategoryLinks
        transactionSubcategoryLinks = rows.transactionSubcategoryLinks
        let recurring = recurringStore.mergingRecordedChanges(series: loadedSeries, occurrences: loadedOcc)
        recurringStore.load(series: recurring.series, occurrences: recurring.occurrences)

        // Lookup tables — moved off MainActor, just assign.
        categoryById = snapshot.categoryById
        categoryIdByName = snapshot.categoryIdByName
        subcategoryById = snapshot.subcategoryById
        subcategoryIdsByCategoryId = snapshot.subcategoryIdsByCategoryId
        subcategoryIdsByTransactionId = snapshot.subcategoryIdsByTransactionId
        subcategoryUsageCountById = snapshot.subcategoryUsageCountById
        subcategoryLastUsedById = snapshot.subcategoryLastUsedById
        parsedDateByDateString = snapshot.parsedDateByDateString
        transactionIdsBySeriesId = snapshot.transactionIdsBySeriesId
        transactionIdsByCategoryName = snapshot.transactionIdsByCategoryName

        // Aggregates: warm-start from CoreData if we have a saved snapshot, else
        // use the cold rebuild performed inside the detached snapshot builder.
        // Either path is now MainActor-cheap — only hash-map assignment + persist
        // scheduling, no per-tx loops.
        // The builder rebuilds the category totals on a first launch, after in-memory
        // changes, and when the saved table no longer matches the transactions
        // (`persistedCategoryAggregatesMatch`); otherwise the saved table is used as is.
        if let coldStart = snapshot.coldStartCategoryAggregates {
            if !needsColdStartCategoryAggregates {
                logger.info("saved category totals did not match the transactions, rebuilt them")
            }
            categoryAggregatesByKey = coldStart
            aggregatesAreFXStale = snapshot.coldStartCategoryAggregatesAreFXStale
            scheduleAggregatePersist()  // write the rebuilt table
        } else {
            // `transactionsByCategoryName` is already populated from the snapshot,
            // so the inner loop in `seedCategoryAggregates` is redundant — seed the
            // aggregate map directly to avoid a second O(N_tx) walk on MainActor.
            seedCategoryAggregateBuckets(from: loadedAggregates)
        }

        // Account aggregates: warm-start from CoreData when a snapshot exists,
        // else use the cold rebuild from the detached task.
        if !needsColdStartAccountAggregates {
            seedAccountAggregates(from: loadedAccountAggregates)
        } else if let coldStart = snapshot.coldStartAccountAggregates {
            accountAggregatesByAccountId = coldStart
            // OR in the account cold-start FX-stale flag so bumpCurrencyRatesVersion
            // rebuilds account aggregates even when no category leg was FX-stale —
            // previously they relied on the category flag being set (cache audit #12).
            aggregatesAreFXStale = aggregatesAreFXStale || snapshot.coldStartAccountAggregatesAreFXStale
            scheduleAccountAggregatePersist()
        }

        categoriesMutationVersion &+= 1
        subcategoriesMutationVersion &+= 1
        // Caches keyed on the mutation counter were filled from partial (pre-load) data.
        mutationVersion &+= 1

        // The full transaction set is now in memory — the ledger maturation gate can safely
        // run; recorded changes are merged and held whole-table saves run.
        finishLoad()

        // baseCurrency is synced from settings by AppCoordinator (fast path / initialize)
        // before this point; the day-change repair rebuilds aggregates if it changed.

        // Extend recurring horizons in background: generates the next future occurrence
        // for any active series that has no future transaction (e.g. yearly series, or any
        // series whose pre-generated future date has now arrived).
        Task(priority: .background) { [weak self] in
            await self?.extendAllActiveSeriesHorizons()
        }
    }

    /// Lightweight startup load: only accounts + categories (fast-path for instant UI).
    /// Full data is loaded by loadData() called afterwards in the background.
    func loadAccountsOnly() async throws {
        let bgContext = CoreDataStack.shared.newBackgroundContext()
        let (accs, cats) = try await bgContext.perform {
            let accs = try bgContext.fetch(AccountEntity.fetchRequest()).map { $0.toAccount() }
            let cats = try bgContext.fetch(CustomCategoryEntity.fetchRequest()).map { $0.toCustomCategory() }
            return (accs, cats)
        }
        // Keep anything changed in memory meanwhile, like the full load does.
        let journal = loadJournal
        let mergedAccounts = journal.accounts.merge(
            into: accs,
            changedRows: journal.accounts.changedIds.compactMap { accountById[$0] },
            id: \.id
        )
        let mergedCategories = journal.categories.merge(
            into: cats,
            changedRows: journal.categories.changedIds.compactMap { categoryById[$0] },
            id: \.id
        )
        isAssigningLoadedRows = true
        accounts = AccountOrderManager.shared.applyOrders(to: mergedAccounts)
        rebuildAccountById()
        isAssigningLoadedRows = false
        categories = CategoryOrderManager.shared.applyOrders(to: mergedCategories)
        rebuildCategoryLookups()
        categoriesMutationVersion &+= 1

        // Memory now holds every account and category: their whole-table saves may run.
        hasLoadedAccountsAndCategories = true
        runHeldWholeTableSaves()
    }

    /// Update base currency (for currency conversions)
    func updateBaseCurrency(_ currency: String) {
        let changed = baseCurrency != currency
        baseCurrency = currency
        cache.invalidateAll() // Currency change affects all cached calculations

        if changed {
            // Aggregates are stored in `baseCurrency`. The old totals are now in
            // the wrong unit, so rebuild from scratch — O(N_tx) but only happens
            // when the user explicitly flips the base currency, not on hot paths.
            rebuildCategoryIndexes()
            categoriesMutationVersion &+= 1
            // A base-currency change invalidates every base-denominated total just as a
            // rate change does — bump so views keyed solely on currencyRatesVersion
            // (e.g. detail-view refresh triggers) re-fire too (cache audit #17).
            currencyRatesVersion &+= 1
        }

        // Currency change requires full balance recalculation in BalanceCoordinator
        Task {
            await balanceCoordinator.recalculateAll(accounts: accounts, transactions: transactions)
        }
    }

    private static let lastLedgerRecalcKey = "lastLedgerRecalcDate"

    /// Recompute realized balances + aggregates when the calendar day has advanced
    /// since the last run (and once on first launch after install/update — which also
    /// repairs balances that drifted before the unified ledger path landed).
    ///
    /// Realized figures exclude future-dated transactions (incl. generated recurring
    /// occurrences); this is the trigger that folds them in once their date arrives.
    /// Idempotent and cheap to call repeatedly — gated to run at most once per day.
    ///
    /// - Returns: `true` if the calendar day changed since the last run (whether or not
    ///   a transaction matured). Callers use this to refresh date-relative consumers —
    ///   notably Insights (forecast `daysRemaining`, period keys, health score) which
    ///   depend on "today" even when no tx matured (cache audit #7).
    @discardableResult
    func recalculateLedgerIfDayChanged(now: Date = Date(), defaults: UserDefaults = .standard) async -> Bool {
        // Single-flight. The recompute below suspends (the aggregates rebuild off the main
        // actor), and the triggers that fire together on foreground — scene `.active`,
        // `applicationDidBecomeActive`, `AppCoordinator.initialize` — would otherwise all
        // pass the day-key check before the first one stamps it. A caller arriving during a
        // pass waits for it, then checks again (and normally finds today already stamped).
        while let running = ledgerRecalcTask {
            _ = await running.value
        }
        let pass = Task { [weak self] () -> Bool in
            guard let self else { return false }
            let dayChanged = await self.recalculateLedgerIfDayChangedNow(now: now, defaults: defaults)
            // Cleared before the result is observable, so a waiter never re-awaits this pass.
            self.ledgerRecalcTask = nil
            return dayChanged
        }
        ledgerRecalcTask = pass
        return await pass.value
    }

    /// One pass of `recalculateLedgerIfDayChanged`; never runs concurrently with another.
    private func recalculateLedgerIfDayChangedNow(now: Date, defaults: UserDefaults) async -> Bool {
        guard !accounts.isEmpty else { return false }

        // Don't stamp the once-per-day gate before the full transaction set is loaded. The
        // two-phase startup populates `accounts` (fast path) well before `transactions` (full
        // loadData). An early invocation — e.g. the applicationDidBecomeActive observer firing
        // in that window — would otherwise scan an empty transaction set, find nothing matured,
        // stamp `lastLedgerRecalcDate = today`, and short-circuit the real post-load recompute.
        // The result: a matured recurring tx loads into history but is never folded into the
        // realized balance until a base-currency change or post-update repair forces a full recalc.
        guard hasCompletedInitialLoad else { return false }

        let last = defaults.string(forKey: Self.lastLedgerRecalcKey)
        let todayKey = LedgerMaturation.dayKey(for: now)
        guard last != todayKey else { return false }

        // Targeted-maturation fast path: when we have a prior run AND no transaction matured
        // since then (none dated in `(last, today]`), the incrementally-maintained balances and
        // aggregates are already correct — skip the O(N_tx × N_accounts) recompute entirely.
        // Most day rollovers have no future tx coming due, so this is the common case and is
        // what removes the per-launch ledger-recalc stall. The recompute still runs whenever
        // something actually matured, and on first launch after install/update (`last == nil`),
        // which doubles as a one-time drift repair. The scan below is O(N_tx) cheap string
        // comparisons — orders of magnitude lighter than the rebuild it guards.
        if let last,
           !transactions.contains(where: { LedgerMaturation.isMatured(dateKey: $0.date, since: last, through: todayKey) }) {
            defaults.set(todayKey, forKey: Self.lastLedgerRecalcKey)
            return true // day changed (date-relative consumers stale) though nothing matured
        }

        // Realized aggregates exclude future tx — a matured tx must now be counted.
        // Rebuilt off the main actor: one pass in a detached task over a Sendable copy,
        // only the assignment (and one persist) here, bumping categoriesMutationVersion.
        // On the main actor this was a 0.6–0.9 s freeze on a 19k set just after Home
        // appeared or on foreground.
        //
        // Not per-transaction deltas for the matured rows: which rows the incremental state
        // already counts is not tracked (one added after midnight before this check is
        // counted already), so a delta could count a row twice. A full rebuild is exact.
        await rebuildRealizedAggregates()
        // Balances recomputed from initialBalance + realized tx (also repairs drift).
        await balanceCoordinator.recalculateAll(accounts: accounts, transactions: transactions)

        defaults.set(todayKey, forKey: Self.lastLedgerRecalcKey)
        return true
    }

    // MARK: - CRUD Operations

    /// Add a new transaction.
    /// Returns the created transaction with generated ID.
    func add(_ transaction: Transaction) async throws -> Transaction {
        // 1. Validate transaction
        try validate(transaction)

        // 2. Generate ID if needed
        let tx: Transaction
        if transaction.id.isEmpty {
            let newId = TransactionIDGenerator.generateID(for: transaction)
            tx = Transaction(
                id: newId,
                date: transaction.date,
                description: transaction.description,
                amount: transaction.amount,
                currency: transaction.currency,
                convertedAmount: transaction.convertedAmount,
                type: transaction.type,
                category: transaction.category,
                subcategory: transaction.subcategory,
                accountId: transaction.accountId,
                targetAccountId: transaction.targetAccountId,
                accountName: transaction.accountName,
                targetAccountName: transaction.targetAccountName,
                targetCurrency: transaction.targetCurrency,
                targetAmount: transaction.targetAmount,
                recurringSeriesId: transaction.recurringSeriesId,
                recurringOccurrenceId: transaction.recurringOccurrenceId,
                createdAt: transaction.createdAt,
                isOneOff: transaction.isOneOff
            )
        } else {
            tx = transaction
        }

        // 3. Create event
        let event = TransactionEvent.added(tx)

        // 4. Apply event (updates state, balances, cache, persistence)
        try await apply(event)


        // 5. Return the created transaction with ID
        return tx
    }

    /// Add multiple transactions in a single batch (optimized for CSV import)
    func addBatch(_ transactions: [Transaction]) async throws {
        guard !transactions.isEmpty else { return }

        // 1. Validate all transactions
        for transaction in transactions {
            try validate(transaction)
        }

        // 2. Generate IDs for transactions that need them
        let txsWithIds = transactions.map { tx -> Transaction in
            if tx.id.isEmpty {
                let newId = TransactionIDGenerator.generateID(for: tx)
                return Transaction(
                    id: newId,
                    date: tx.date,
                    description: tx.description,
                    amount: tx.amount,
                    currency: tx.currency,
                    convertedAmount: tx.convertedAmount,
                    type: tx.type,
                    category: tx.category,
                    subcategory: tx.subcategory,
                    accountId: tx.accountId,
                    targetAccountId: tx.targetAccountId,
                    accountName: tx.accountName,
                    targetAccountName: tx.targetAccountName,
                    targetCurrency: tx.targetCurrency,
                    targetAmount: tx.targetAmount,
                    recurringSeriesId: tx.recurringSeriesId,
                    recurringOccurrenceId: tx.recurringOccurrenceId,
                    createdAt: tx.createdAt,
                    isOneOff: tx.isOneOff
                )
            } else {
                return tx
            }
        }

        // 3. Create bulk event
        let event = TransactionEvent.bulkAdded(txsWithIds)

        // 4. Apply event (updates state, balances, cache)
        // Note: If in import mode, persistence is deferred
        try await apply(event)

    }

    /// Begin import mode (defers persistence until finishImport)
    func beginImport() {
        isImporting = true
    }

    /// Finish import mode and persist all changes
    func finishImport() async throws {
        // The saves below replace whole tables. Never write them from partial memory: wait
        // out a load in flight, and refuse if the store was never fully loaded.
        await waitForLoadInFlight()
        guard hasCompletedInitialLoad else {
            logger.error("finishImport refused: the store has not finished loading")
            throw TransactionStoreError.persistenceFailed(CocoaError(.fileWriteUnknown))
        }

        let txCount = transactions.count
        logger.debug("finishImport START — tx:\(txCount) acc:\(self.accounts.count) cat:\(self.categories.count)")

        // CRITICAL: Use synchronous save to ensure data is persisted before returning
        // This prevents data loss if app is terminated immediately after import
        // IMPORTANT: Save in correct order - accounts FIRST, then transactions (for relationships)
        do {
            if let coreDataRepo = repository as? CoreDataRepository {
                // Save accounts BEFORE transactions (required for Core Data relationships)
                logger.debug("finishImport: saving accounts…")
                try coreDataRepo.saveAccountsSync(accounts)
                logger.debug("finishImport: saving categories…")
                try coreDataRepo.saveCategoriesSync(categories)

                try coreDataRepo.saveSubcategoriesSync(subcategories)
                try coreDataRepo.saveCategorySubcategoryLinksSync(categorySubcategoryLinks)

                // Save transactions AFTER accounts (so account relationships can be established)
                logger.debug("finishImport: saving \(txCount) transactions via saveTransactionsSync…")
                try coreDataRepo.saveTransactionsSync(transactions)
                logger.debug("finishImport: saveTransactionsSync DONE")
                try coreDataRepo.saveTransactionSubcategoryLinksSync(transactionSubcategoryLinks)
            } else {
                // Fallback to async save for non-CoreData repositories
                repository.saveAccounts(accounts)
                repository.saveCategories(categories)

                repository.saveSubcategories(subcategories)
                repository.saveCategorySubcategoryLinks(categorySubcategoryLinks)

                repository.saveTransactions(transactions)
                repository.saveTransactionSubcategoryLinks(transactionSubcategoryLinks)
            }

            // Save recurring data
            recurringStore.saveSeries()
            recurringStore.saveOccurrences()

        } catch {
            logger.error("finishImport FAILED: \(error.localizedDescription)")
            throw TransactionStoreError.persistenceFailed(error)
        }

        // Mark import done ONLY after all saves have succeeded.
        // Setting this earlier would fire ContentView observers while CoreData writes are still in progress.
        isImporting = false

        // Aggregate index was maintained in-memory throughout the import via
        // `categoryIndexAdd`; persist the final snapshot now so the next launch
        // warm-starts from CoreData instead of doing the O(N_tx) rebuild.
        await flushAggregatePersist()

        // Subcategory link persists are debounced on the hot path; flush any
        // pending writes synchronously so the import is fully durable.
        flushSubcategoryLinkPersist()

        // Same for recurring series + occurrences persistence.
        recurringStore.flushPersist()

        // Account aggregates were maintained in-memory via per-tx deltas; persist
        // final state so the next launch warm-starts.
        await flushAccountAggregatePersist()

        logger.debug("finishImport DONE")
    }

    /// Update an existing transaction.
    /// - Parameter allowSeriesDetach: pass `true` when the caller *intends* to unlink the
    ///   transaction from its recurring series (the edit screen's explicit "Never" option).
    ///   Left `false`, an edit that drops a live `recurringSeriesId` is rejected — that is
    ///   almost always a caller forgetting to carry the field over, not user intent.
    func update(_ transaction: Transaction, allowSeriesDetach: Bool = false) async throws {
        guard let old = transactionById[transaction.id] else {
            throw TransactionStoreError.transactionNotFound
        }

        // Validate
        try validate(transaction)

        // Additional validation for update
        guard old.id == transaction.id else {
            throw TransactionStoreError.idMismatch
        }

        // Cannot silently drop a link to a series that still exists.
        // A DANGLING link (series already deleted, or lost while its transactions
        // survived) is not worth protecting: refusing the edit only made such a
        // transaction permanently uneditable — the visible symptom was
        // "cannot remove recurring series" when editing an auto-posted deposit
        // interest accrual, whose edit screen hides the recurring control and
        // therefore always saves `recurringSeriesId == nil`.
        if !allowSeriesDetach,
           let oldSeriesId = old.recurringSeriesId,
           transaction.recurringSeriesId == nil,
           recurringStore.seriesById[oldSeriesId] != nil {
            throw TransactionStoreError.cannotRemoveRecurring
        }

        // Create event
        let event = TransactionEvent.updated(old: old, new: transaction)

        // Apply event
        try await apply(event)

    }

    /// Marks a purchase as one-off, or takes the mark off (the week's review, the edit form). Past
    /// `validate`, as links to a subscription go: nothing else changes, and a category renamed or
    /// deleted since would refuse it.
    func setOneOff(_ isOneOff: Bool, transactionId: String) async throws {
        guard let old = transactionById[transactionId] else { throw TransactionStoreError.transactionNotFound }
        guard old.isOneOff != isOneOff else { return }
        try await apply(TransactionEvent.updated(old: old, new: old.withOneOff(isOneOff)))
    }

    /// Updates several existing transactions as ONE `.bulkUpdated` event: one state pass,
    /// one balance recalculation for the touched accounts, one CoreData save. Per row
    /// (`update(_:)` in a loop) each cost an O(N) array scan, a blocking fetch + save and
    /// a history-list rebuild: 1–2 s for 200 rows.
    ///
    /// Each row gets the checks `update(_:)` runs (it exists, `validate`, no silent drop of
    /// a live series link); a row that fails them is left out instead of failing the
    /// batch — what a loop of `try? update(_:)` did. A repeated id keeps its last version.
    /// - Returns: the rows saved.
    @discardableResult
    func updateBatch(_ rows: [Transaction]) async -> [Transaction] {
        var latest: [String: Transaction] = [:]
        var order: [String] = []
        for row in rows {
            if latest.updateValue(row, forKey: row.id) == nil {
                order.append(row.id)
            }
        }
        var changes: [TransactionChange] = []
        changes.reserveCapacity(order.count)
        for id in order {
            guard let new = latest[id], let old = transactionById[id] else { continue }
            guard (try? validate(new)) != nil else { continue }
            if let oldSeriesId = old.recurringSeriesId,
               new.recurringSeriesId == nil,
               recurringStore.seriesById[oldSeriesId] != nil {
                continue
            }
            changes.append(TransactionChange(old: old, new: new))
        }
        guard !changes.isEmpty else { return [] }
        do {
            try await apply(.bulkUpdated(changes))
        } catch {
            return []
        }
        return changes.map(\.new)
    }

    /// Rewrites a renamed category on every transaction and recurring series that
    /// still carries the old name. Call AFTER `renameCategoryIndexKeys`, which has
    /// already moved the name-keyed indexes and aggregates; this makes the stored
    /// strings agree with them, so relaunch, `validate` and series generation see
    /// the new name. Categories are referenced by name everywhere, so without this a
    /// rename left old transactions uneditable (`categoryNotFound`) and emptied the
    /// category after relaunch.
    ///
    /// Deliberately not routed through `apply(.updated)` per row: that would re-run the
    /// category index update against indexes already moved, and costs O(N) per row.
    func renameCategoryInTransactions(from oldName: String, to newName: String, type: TransactionType) {
        guard oldName != newName else { return }

        var renamedIds: [String] = []
        for index in transactions.indices {
            let tx = transactions[index]
            guard tx.category == oldName,
                  tx.type != .internalTransfer,
                  tx.type.categoryPickerSourceType == type else { continue }
            let renamed = tx.renamingCategory(to: newName)
            transactions[index] = renamed
            transactionById[renamed.id] = renamed
            renamedIds.append(renamed.id)
        }

        // A same-named category of the other type would make a series ambiguous
        // (series carry no category type), so only rename when the old name is gone.
        if !categories.contains(where: { $0.name == oldName }) {
            var seriesChanged = false
            for series in recurringStore.recurringSeries where series.category == oldName {
                var updated = series
                updated.category = newName
                recurringStore.handleSeriesUpdated(old: series, new: updated)
                seriesChanged = true
            }
            if seriesChanged {
                recurringStore.saveSeries()
            }
        }

        guard !renamedIds.isEmpty else { return }
        noteProvisionalChange(\.transactions, changed: renamedIds)
        repository.renameTransactionsCategory(ids: renamedIds, to: newName)
        cache.invalidateAll()
        mutationVersion &+= 1
    }

    /// What `mergeCategory` did, for `undoCategoryMerge`.
    struct CategoryMerge: Equatable {
        /// The category that was folded in and deleted.
        let removed: CustomCategory
        let intoId: String
        /// The transactions and the series that carried its name.
        let transactionIds: [String]
        let seriesIds: [String]
    }

    /// Folds one category into another of the same type: its transactions and recurring series
    /// take the other's name and it is deleted (its budget goes with it). The name-keyed
    /// indexes and aggregates are rebuilt whole, since two names' buckets become one. nil when
    /// either is gone or their types differ.
    func mergeCategory(_ fromId: String, into intoId: String) -> CategoryMerge? {
        guard fromId != intoId, let from = categoryById[fromId], let into = categoryById[intoId],
              from.type == into.type, from.name != into.name else { return nil }
        let transactionIds = transactions
            .filter { $0.category == from.name && $0.type != .internalTransfer && $0.type.categoryPickerSourceType == from.type }
            .map(\.id)
        // Series carry no category type: they follow only when no other category keeps the name.
        let nameStays = categories.contains { $0.id != fromId && $0.name == from.name }
        let seriesIds = nameStays ? [] : recurringStore.recurringSeries.filter { $0.category == from.name }.map(\.id)

        deleteCategory(fromId)
        renameCategoryInTransactions(from: from.name, to: into.name, type: from.type)
        rebuildCategoryIndexes()
        categoriesMutationVersion &+= 1
        return CategoryMerge(removed: from, intoId: intoId, transactionIds: transactionIds, seriesIds: seriesIds)
    }

    /// Puts a merged category back with the transactions and series it had, where they still
    /// carry the name they were given (one edited since stays as it is).
    func undoCategoryMerge(_ merge: CategoryMerge) {
        guard categoryById[merge.removed.id] == nil, let intoName = categoryById[merge.intoId]?.name else { return }
        addCategory(merge.removed)
        // A same-named category made meanwhile: nothing to put back into.
        guard categoryById[merge.removed.id] != nil else { return }

        let ids = Set(merge.transactionIds)
        var movedIds: [String] = []
        for index in transactions.indices where ids.contains(transactions[index].id) && transactions[index].category == intoName {
            let moved = transactions[index].renamingCategory(to: merge.removed.name)
            transactions[index] = moved
            transactionById[moved.id] = moved
            movedIds.append(moved.id)
        }
        let seriesIds = Set(merge.seriesIds)
        var seriesChanged = false
        for series in recurringStore.recurringSeries where seriesIds.contains(series.id) && series.category == intoName {
            var updated = series
            updated.category = merge.removed.name
            recurringStore.handleSeriesUpdated(old: series, new: updated)
            seriesChanged = true
        }
        if seriesChanged { recurringStore.saveSeries() }
        if !movedIds.isEmpty {
            noteProvisionalChange(\.transactions, changed: movedIds)
            repository.renameTransactionsCategory(ids: movedIds, to: merge.removed.name)
            cache.invalidateAll()
            mutationVersion &+= 1
        }
        rebuildCategoryIndexes()
        categoriesMutationVersion &+= 1
    }

    /// Delete a transaction
    func delete(_ transaction: Transaction) async throws {
        guard transactionById[transaction.id] != nil else {
            throw TransactionStoreError.transactionNotFound
        }

        // Validate deletion
        if transaction.category == "Deposit Interest" {
            throw TransactionStoreError.cannotDeleteDepositInterest
        }

        // Create event
        let event = TransactionEvent.deleted(transaction)

        // Apply event
        try await apply(event)

    }

    /// Transfer between accounts (convenience method)
    /// - Parameter convertedAmount: what leaves the source account, in its currency, when
    ///   `currency` is another one. Without it the source is debited the raw `amount`.
    func transfer(
        from sourceId: String,
        to targetId: String,
        amount: Double,
        currency: String,
        convertedAmount: Double? = nil,
        targetAmount: Double? = nil,
        targetCurrency: String? = nil,
        date: String,
        description: String
    ) async throws {
        // Validate accounts exist (O(1) via accountById)
        guard accountById[sourceId] != nil else {
            throw TransactionStoreError.accountNotFound
        }

        guard accountById[targetId] != nil else {
            throw TransactionStoreError.targetAccountNotFound
        }

        // Create transfer transaction
        let transaction = Transaction(
            id: "",  // Will be generated
            date: date,
            description: description,
            amount: amount,
            currency: currency,
            convertedAmount: convertedAmount,
            type: .internalTransfer,
            category: TransactionType.transferCategoryName,
            accountId: sourceId,
            targetAccountId: targetId,
            targetCurrency: targetCurrency ?? currency,
            targetAmount: targetAmount ?? amount
        )

        // Use add operation
        _ = try await add(transaction)

    }


    // MARK: - Private Helpers

    /// Apply an event to the store: updates state, balances, cache, and persists
    internal func apply(_ event: TransactionEvent) async throws {
        // 0. A batch never adds a transaction the store already holds. Two generation passes
        //    over one series (or a re-delivered batch) appended a second copy with the same
        //    id: listed twice, counted twice in balances and inserted twice into CoreData.
        var event = event
        if case .bulkAdded(let txs) = event {
            let fresh = txs.filter { !transactionIdSet.contains($0.id) }
            if fresh.isEmpty { return }
            if fresh.count != txs.count { event = .bulkAdded(fresh) }
        }

        // 1. Update state (SSOT)
        updateState(event)
        mutationVersion &+= 1

        // 2. Update balances (incremental, awaited for consistency)
        await updateBalances(for: event)

        // 2b. A deleted loan payment comes off its loan (TransactionStore+LoanPayments).
        if case .deleted(let transaction) = event {
            await rollBackLoanPayment(transaction)
        }

        // 3. Granular cache invalidation — only invalidate what changed
        invalidateCache(for: event)

        // 4. Incremental persist — O(1) per event (no await needed)
        if !isImporting {
            persistIncremental(event)
        }

        // 4b. Bulk edits/deletes write every row in ONE background save, awaited so the
        //     rows are on disk when the caller resumes, as with the per-row paths.
        await persistBulkChange(event)

        // 4c. Who listens for new records (the spending reminder, the activation milestones,
        //     Ten's record streak).
        switch event {
        case .added(let tx):
            onRecorded?([tx])
            if !isImporting && !isCommittingImport { onOwnRecords?([tx]) }
        case .bulkAdded(let txs):
            onRecorded?(txs)
            if !isImporting && !isCommittingImport { onOwnRecords?(txs) }
        case .seriesCreated(let series): onSeriesCreated?(series)
        default: break
        }

        // 5. Debounced sync — coalesces rapid mutations (e.g., batch adds)
        // @Observable automatically notifies SwiftUI for TransactionStore property changes.
        // Debounced sync handles cache invalidation and insights recompute.
        syncDebounceTask?.cancel()
        syncDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(16)) // ~1 frame
            guard !Task.isCancelled else { return }
            // Pass batchMode=true during import so InsightsVM isn't invalidated on every batch.
            self?.coordinator?.syncTransactionStoreToViewModels(batchMode: self?.isImporting ?? false)
        }
    }

    /// Update state based on event
    private func updateState(_ event: TransactionEvent) {
        // A load in flight would overwrite this change with what it fetched: record it.
        noteProvisionalChange(event)

        switch event {
        case .added(let tx):
            transactions.append(tx)
            transactionsCount = transactions.count
            transactionIdSet.insert(tx.id)
            transactionById[tx.id] = tx
            indexAdd(tx)
            categoryIndexAdd(tx)
            subcategoryIndexAdd(tx)
            seriesIndexAdd(tx)
            accountAggregatesAdd(tx)

        case .updated(let old, let new):
            if let index = transactions.firstIndex(where: { $0.id == old.id }) {
                transactions[index] = new
            }
            // IDs don't change on update
            transactionById[new.id] = new
            indexUpdate(old: old, new: new)
            categoryIndexUpdate(old: old, new: new)
            subcategoryIndexUpdate(old: old, new: new)
            seriesIndexUpdate(old: old, new: new)
            accountAggregatesUpdate(old: old, new: new)

        case .deleted(let tx):
            // O(1) removal via index lookup; replaces O(N) `removeAll { $0.id == tx.id }`.
            if let index = transactions.firstIndex(where: { $0.id == tx.id }) {
                transactions.remove(at: index)
            }
            transactionsCount = transactions.count
            transactionIdSet.remove(tx.id)
            transactionById.removeValue(forKey: tx.id)
            indexRemove(tx)
            categoryIndexRemove(tx)
            subcategoryIndexRemove(tx)
            seriesIndexRemove(tx)
            accountAggregatesRemove(tx)

        case .bulkAdded(let txs):
            transactions.append(contentsOf: txs)
            transactionsCount = transactions.count
            transactionIdSet.formUnion(txs.map { $0.id })
            for tx in txs {
                transactionById[tx.id] = tx
                indexAdd(tx)
                categoryIndexAdd(tx)
                subcategoryIndexAdd(tx)
                seriesIndexAdd(tx)
                accountAggregatesAdd(tx)
            }

        case .bulkUpdated(let changes):
            updateStateForBulkUpdate(changes)

        case .bulkDeleted(let txs):
            updateStateForBulkDelete(txs)

        // MARK: - Recurring Series Events (delegated to RecurringStore)

        case .seriesCreated(let series):
            recurringStore.handleSeriesCreated(series)

        case .seriesUpdated(let old, let new):
            recurringStore.handleSeriesUpdated(old: old, new: new)

        case .seriesStopped(let seriesId, _):
            recurringStore.handleSeriesStopped(seriesId: seriesId)

        case .seriesDeleted(let seriesId, _):
            recurringStore.handleSeriesDeleted(seriesId: seriesId)
        }
    }

    // MARK: - Recurring Transaction Generation

    /// Generate and add transactions for a recurring series.
    /// Helper method used by createSeries and updateSeries.
    /// - Parameters:
    ///   - series: The recurring series to generate transactions for
    ///   - horizonMonths: Number of months ahead to generate (default: 3)
    internal func generateAndAddTransactions(for series: RecurringSeries, horizonMonths: Int = 3) async throws {
        let existingTransactionIds = transactionIdSet
        let result = recurringGenerator.generateTransactions(
            series: [series],
            existingOccurrences: recurringOccurrences,
            existingTransactionIds: existingTransactionIds,
            accounts: accounts,
            baseCurrency: baseCurrency,
            horizonMonths: horizonMonths,
            typeOf: { occurrenceType(of: $0) }
        )

        // Add generated transactions via bulkAdded event
        if !result.transactions.isEmpty {
            let bulkEvent = TransactionEvent.bulkAdded(result.transactions)
            try await apply(bulkEvent)

            // Track occurrences
            recurringStore.appendOccurrences(result.occurrences)
            recurringStore.saveOccurrences()
        }
    }

    /// Validate a transaction before adding/updating
    private func validate(_ transaction: Transaction) throws {
        // Amount validation
        guard transaction.amount > 0 else {
            throw TransactionStoreError.invalidAmount
        }

        // Account exists (if specified) — O(1) via accountById dict
        // Allow transactions without accountId (e.g., recurring subscriptions without account)
        if let accountId = transaction.accountId, !accountId.isEmpty {
            guard accountById[accountId] != nil else {
                throw TransactionStoreError.accountNotFound
            }
        }

        // Target account exists (for transfers) — O(1) via accountById dict
        if let targetId = transaction.targetAccountId, !targetId.isEmpty {
            guard accountById[targetId] != nil else {
                throw TransactionStoreError.targetAccountNotFound
            }
        }

        // Category exists (for expense/income — skip system types with internal category names).
        // Note: Empty category is intentionally allowed — represents "uncategorized" transactions.
        // CSV import and voice input may produce transactions without a category.
        switch transaction.type {
        case .internalTransfer, .loanPayment, .loanEarlyRepayment,
             .depositTopUp, .depositWithdrawal, .depositInterestAccrual:
            break
        default:
            if !transaction.category.isEmpty {
                guard categories.contains(where: { $0.name == transaction.category }) else {
                    throw TransactionStoreError.categoryNotFound
                }
            }
        }
    }

    /// Update balances for affected accounts
    /// ✅ REFACTORED: Use incremental updates instead of full recalculation
    /// This fixes the balance doubling bug by applying transaction deltas instead of recalculating from initialBalance
    private func updateBalances(for event: TransactionEvent) async {
        // Get affected account IDs from event
        let affectedAccounts = event.affectedAccounts

        guard !affectedAccounts.isEmpty else {
            return
        }

        // Incremental balance updates — O(1) per transaction via BalanceCoordinator
        switch event {
        case .added(let transaction):
            await balanceCoordinator.updateForTransaction(
                transaction,
                operation: .add(transaction)
            )

        case .deleted(let transaction):
            await balanceCoordinator.updateForTransaction(
                transaction,
                operation: .remove(transaction)
            )

        case .updated(let old, let new):
            await balanceCoordinator.updateForTransaction(
                new,
                operation: .update(old: old, new: new)
            )

        case .bulkAdded(let transactions):
            for transaction in transactions {
                await balanceCoordinator.updateForTransaction(
                    transaction,
                    operation: .add(transaction)
                )
            }

        case .bulkUpdated, .bulkDeleted:
            // One recalculation of the touched accounts instead of a per-row incremental
            // update — each of those published the balances and started a CoreData save.
            guard bulkChangeCanMoveBalances(event) else { return }
            await recalculateBalancesAfterBulkChange(affectedAccounts)

        default:
            break
        }
    }

    /// Whether a bulk event can move a balance at all. Where the per-row path applied a
    /// zero delta, the bulk path leaves balances alone too: a future-dated row contributes
    /// nothing (`LedgerPolicyRule.isRealized`, the first gate of
    /// `BalanceCalculationEngine.contribution`), and neither does an edit that keeps every
    /// field `contribution` reads — "apply to similar", (un)linking or detaching a series.
    private func bulkChangeCanMoveBalances(_ event: TransactionEvent) -> Bool {
        switch event {
        case .bulkDeleted(let txs):
            return txs.contains { LedgerPolicyRule.isRealized(FastDateParser.date(from: $0.date)) }
        case .bulkUpdated(let changes):
            return changes.contains { !Self.balanceFieldsMatch($0.old, $0.new) }
        default:
            return true
        }
    }

    /// The fields `BalanceCalculationEngine.contribution` reads (plus `targetCurrency`).
    /// Extend this when `contribution` starts reading another one.
    private static func balanceFieldsMatch(_ lhs: Transaction, _ rhs: Transaction) -> Bool {
        lhs.type == rhs.type
            && lhs.accountId == rhs.accountId
            && lhs.targetAccountId == rhs.targetAccountId
            && lhs.amount == rhs.amount
            && lhs.currency == rhs.currency
            && lhs.convertedAmount == rhs.convertedAmount
            && lhs.targetAmount == rhs.targetAmount
            && lhs.targetCurrency == rhs.targetCurrency
            && lhs.date == rhs.date
            && lhs.createdAt == rhs.createdAt
    }

    /// Exact balances for `accountIds` after a bulk edit/delete, from the same rule as
    /// every recalculation (`initialBalance` + Σ realized contributions). Only the rows
    /// that touch these accounts are passed, in array order — the summation order of
    /// `recalculateAll` — so each balance is the same to the bit as a full recalculation.
    /// `recalculateAccounts` walks that list once per account; when that would cost more
    /// than one pass over everything, `recalculateAll` runs instead.
    private func recalculateBalancesAfterBulkChange(_ accountIds: Set<String>) async {
        let ids = accountIds.filter { accountById[$0] != nil }
        guard !ids.isEmpty else { return }
        let relevant = transactions.filter { tx in
            if let id = tx.accountId, ids.contains(id) { return true }
            if let id = tx.targetAccountId, ids.contains(id) { return true }
            return false
        }
        if ids.count * relevant.count > transactions.count {
            await balanceCoordinator.recalculateAll(accounts: accounts, transactions: transactions)
        } else {
            await balanceCoordinator.recalculateAccounts(ids, accounts: accounts, transactions: relevant)
        }
    }

    /// Update balance when adding a transaction
    /// Incremental persist — O(1) per transaction event.
    /// Replaces `saveTransactions([all transactions])` which was O(3N) = ~57,000 ops for 19k records.
    /// - .added: insertTransaction -- creates one CoreData entity (O(1))
    /// - .deleted: no-op -- deleteTransactionImmediately already called in invalidateCache(for:)
    /// - .updated: updateTransactionFields -- fetches by PK and updates fields (O(1))
    /// - .bulkAdded: batchInsertTransactions -- NSBatchInsertRequest (O(N) but fast)
    /// - series events: keep full save (small datasets, infrequent)
    private func persistIncremental(_ event: TransactionEvent) {
        switch event {
        case .added(let tx):
            repository.insertTransaction(tx)

        case .deleted:
            // deleteTransactionImmediately already called in invalidateCache(for:) — no-op here
            break

        case .updated(_, let new):
            repository.updateTransactionFields(new)

        case .bulkAdded(let txs):
            repository.batchInsertTransactions(txs)

        case .bulkUpdated, .bulkDeleted:
            // One awaited background save: persistBulkChange, step 4b of apply().
            break

        case .seriesCreated, .seriesUpdated, .seriesStopped, .seriesDeleted:
            // Recurring series are small datasets; use the existing full-save path
            recurringStore.saveSeries()
            recurringStore.saveOccurrences()
        }
    }

    /// Bulk events: all rows in one background save (`id IN` fetch, one `save()`, one
    /// merge into the view context — the history list rebuilds once, not once per row).
    /// A delete is written even during an import, like the per-row delete in
    /// `invalidateCache(for:)`; an edit waits for `finishImport`, like `.updated`.
    private func persistBulkChange(_ event: TransactionEvent) async {
        switch event {
        case .bulkDeleted(let txs):
            await repository.deleteTransactions(ids: txs.map(\.id))
        case .bulkUpdated(let changes):
            guard !isImporting else { return }
            await repository.updateTransactionsFields(changes.map(\.new))
        default:
            return
        }
    }

    /// Granular cache invalidation based on event type.
    /// Only invalidates affected cache keys instead of clearing everything.
    private func invalidateCache(for event: TransactionEvent) {
        // Summary is always affected by any transaction change
        cache.remove(UnifiedTransactionCache.Key.summary)
        cache.remove(UnifiedTransactionCache.Key.summaryFiltered)

        // Category expenses always affected
        cache.remove(UnifiedTransactionCache.Key.categoryExpenses)

        // The debounced syncTransactionStoreToViewModels() handles cache invalidation.
        // @Observable tracking on `transactions` array ensures dependent computed
        // properties in QuickAddCoordinator recompute automatically.

        switch event {
        case .added(let tx):
            cache.remove(UnifiedTransactionCache.Key.dailyExpenses(date: tx.date))

        case .deleted(let tx):
            cache.remove(UnifiedTransactionCache.Key.dailyExpenses(date: tx.date))
            // Immediately delete from CoreData so the deletion is persisted
            // even if the app is killed before the async saveTransactions() Task completes.
            repository.deleteTransactionImmediately(id: tx.id)

        case .updated(let old, let new):
            cache.remove(UnifiedTransactionCache.Key.dailyExpenses(date: old.date))
            if old.date != new.date {
                cache.remove(UnifiedTransactionCache.Key.dailyExpenses(date: new.date))
            }

        case .bulkAdded, .bulkUpdated, .bulkDeleted:
            // Bulk operations affect too many keys — full invalidation
            cache.invalidateAll()

        case .seriesCreated, .seriesUpdated, .seriesStopped, .seriesDeleted:
            // Recurring events may affect multiple dates — full invalidation for safety
            cache.invalidateAll()
        }
    }

    // MARK: - Account Index Maintenance

    /// Rebuild `accountById` from the current `accounts` array.
    /// Called from `loadData`, `loadAccountsOnly`, and every account CRUD operation
    /// in TransactionStore+AccountCRUD.swift. The accounts array is small (~50 entries)
    /// so a full rebuild is cheap and easier to reason about than incremental sync.
    /// Also bumps `accountsMutationVersion` so downstream caches (AccountsViewModel
    /// regular/deposit/loan filters) can detect invalidation cheaply.
    ///
    /// It is also where account changes made while a load may overwrite memory are
    /// recorded (TransactionStore+LoadMerge.swift): every path that mutates `accounts`
    /// ends here, including ones outside the account CRUD (loan payment rollback).
    internal func rebuildAccountById() {
        let previous = accountById
        accountById = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        accountsMutationVersion &+= 1
        if !isAssigningLoadedRows {
            noteProvisionalChanges(\.accounts, from: previous, to: accountById)
        }

        // The toggle "Include in balance" moves the category totals and the limits.
        let counted = CountedMoney(accounts: accounts)
        guard counted != categoryAggregatesCounted else { return }
        if isAssigningLoadedRows || !hasCompletedInitialLoad {
            // The load builds the totals from these accounts.
            categoryAggregatesCounted = counted
        } else {
            Task { [weak self] in
                await self?.rebuildRealizedAggregates()
            }
        }
    }

    // MARK: - Per-Account Index Maintenance

    /// Guarantees `transactionById` mirrors `transactions`.
    ///
    /// Grouping indexes store ids and resolve through `transactionById`, so a cold rebuild
    /// driven off the `transactions` array silently produces empty buckets if that map is
    /// stale. Production only assigns `transactions` inside `loadData()`, which sets
    /// `transactionById` on the same line — but the coupling is invisible at the rebuild
    /// call sites, so they self-heal instead of trusting it.
    ///
    /// O(1) when already in sync, which is every production call.
    internal func ensureTransactionByIdInSync() {
        guard transactionById.count != transactions.count else { return }
        var byId: [String: Transaction] = [:]
        byId.reserveCapacity(transactions.count)
        for tx in transactions { byId[tx.id] = tx }
        transactionById = byId
    }

    private func rebuildAccountIndex(from txs: [Transaction]) {
        var index: [String: [String]] = [:]
        index.reserveCapacity(accounts.count)
        for tx in txs {
            if let id = tx.accountId { index[id, default: []].append(tx.id) }
            if let id = tx.targetAccountId { index[id, default: []].append(tx.id) }
        }
        transactionIdsByAccount = index
    }

    private func indexAdd(_ tx: Transaction) {
        if let id = tx.accountId { transactionIdsByAccount[id, default: []].append(tx.id) }
        if let id = tx.targetAccountId { transactionIdsByAccount[id, default: []].append(tx.id) }
    }

    private func indexRemove(_ tx: Transaction) {
        // Buckets hold ids, so removal is a direct `firstIndex(of:)` on String —
        // no closure, no Transaction equality walk.
        if let id = tx.accountId,
           let i = transactionIdsByAccount[id]?.firstIndex(of: tx.id) {
            transactionIdsByAccount[id]?.remove(at: i)
            if transactionIdsByAccount[id]?.isEmpty == true { transactionIdsByAccount.removeValue(forKey: id) }
        }
        if let id = tx.targetAccountId,
           let i = transactionIdsByAccount[id]?.firstIndex(of: tx.id) {
            transactionIdsByAccount[id]?.remove(at: i)
            if transactionIdsByAccount[id]?.isEmpty == true { transactionIdsByAccount.removeValue(forKey: id) }
        }
    }

    private func indexUpdate(old: Transaction, new: Transaction) {
        // Account links may change on edit — remove from old buckets, insert into new ones.
        if old.accountId != new.accountId || old.targetAccountId != new.targetAccountId {
            indexRemove(old)
            indexAdd(new)
            return
        }
        // Same buckets, same id — nothing to do. The old code had to overwrite the stored
        // Transaction value here so edits (date/amount/category) were visible through the
        // index; buckets now hold ids and resolve through `transactionById`, which
        // `updateState` has already refreshed, so the new field values are picked up for
        // free. Forgetting a field here is no longer possible.
    }

    // MARK: - Bulk State Maintenance

    /// `.bulkDeleted`: what `.deleted` does per row, with every array and bucket filtered
    /// once for the whole set. Per row it was a `firstIndex` scan of `transactions` (O(N))
    /// plus one of each bucket — quadratic for an account's or a category's transactions.
    private func updateStateForBulkDelete(_ txs: [Transaction]) {
        guard !txs.isEmpty else { return }
        assert(
            !txs.contains(where: {
                self.isPaymentToLiveLoan($0)
                    && !self.accountsDeletedWithBulkRows.contains($0.targetAccountId ?? "")
            }),
            "a payment to a live loan must go through .deleted to roll its loan back — use deleteTransactionsInBulk"
        )
        let ids = Set(txs.map(\.id))
        transactions.removeAll { ids.contains($0.id) }
        transactionsCount = transactions.count
        transactionIdSet.subtract(ids)
        for id in ids { transactionById.removeValue(forKey: id) }

        var accountIds = Set<String>()
        for tx in txs {
            if let id = tx.accountId { accountIds.insert(id) }
            if let id = tx.targetAccountId { accountIds.insert(id) }
        }
        Self.removeIds(ids, fromBuckets: accountIds, of: &transactionIdsByAccount)
        categoryIndexRemoveBulk(txs, ids: ids)
        for tx in txs { subcategoryIndexRemove(tx) }
        seriesIndexRemoveBulk(txs, ids: ids)
        accountAggregatesRemoveBulk(txs)
    }

    /// `.bulkUpdated`: what `.updated` does per row, with one pass over `transactions`
    /// instead of a `firstIndex` scan per row, and the moved ids taken out of each bucket
    /// once. Account aggregates go through the per-row `accountAggregatesUpdate`: the bulk
    /// callers change no field it reacts to, so it patches (and persists) nothing.
    private func updateStateForBulkUpdate(_ changes: [TransactionChange]) {
        guard !changes.isEmpty else { return }
        var replacements: [String: Transaction] = [:]
        replacements.reserveCapacity(changes.count)
        for change in changes { replacements[change.new.id] = change.new }
        Self.replaceRows(of: &transactions, with: replacements)
        for change in changes { transactionById[change.new.id] = change.new }

        let moved = changes.filter {
            $0.old.accountId != $0.new.accountId || $0.old.targetAccountId != $0.new.targetAccountId
        }
        if !moved.isEmpty {
            var accountIds = Set<String>()
            for change in moved {
                if let id = change.old.accountId { accountIds.insert(id) }
                if let id = change.old.targetAccountId { accountIds.insert(id) }
            }
            Self.removeIds(Set(moved.map(\.old.id)), fromBuckets: accountIds, of: &transactionIdsByAccount)
            for change in moved { indexAdd(change.new) }
        }
        categoryIndexUpdateBulk(changes)
        for change in changes { subcategoryIndexUpdate(old: change.old, new: change.new) }
        seriesIndexUpdateBulk(changes)
        for change in changes { accountAggregatesUpdate(old: change.old, new: change.new) }
    }

    /// Replaces each row whose id has a replacement — one in-place pass, one observation
    /// notification (the whole array goes through a single `inout` access).
    private static func replaceRows(of rows: inout [Transaction], with replacements: [String: Transaction]) {
        for index in rows.indices {
            if let replacement = replacements[rows[index].id] {
                rows[index] = replacement
            }
        }
    }
}

// MARK: - Debug Helpers

