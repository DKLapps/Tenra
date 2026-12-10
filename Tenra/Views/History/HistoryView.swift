//
//  HistoryView.swift
//  Tenra
//
//  Created on 2024
//  Optimized on 2026-01-27 (Phase 2: Decomposition)
//  Task 10 (2026-02-23): Wired to TransactionPaginationController (FRC-based)
//

import SwiftUI
import os

private let historyLogger = Logger(subsystem: "Tenra", category: "HistoryView")

struct HistoryView: View {
    // MARK: - Dependencies

    let transactionsViewModel: TransactionsViewModel
    let accountsViewModel: AccountsViewModel
    let categoriesViewModel: CategoriesViewModel
    /// FRC-based pagination controller (read-only, set from AppCoordinator).
    let paginationController: TransactionPaginationController
    @Environment(TimeFilterManager.self) private var timeFilterManager

    // MARK: - Managers

    @State private var filterCoordinator = HistoryFilterCoordinator()
    @State private var expensesCache = DateSectionExpensesCache()
    /// Amount index for the numeric search, built off the main actor while typing.
    @State private var amountSearch = TransactionAmountSearch.Cache()
    /// The history's frequent merchants for the search suggestions, and the
    /// `mutationVersion` they were found at.
    @State private var merchantSamples: [String] = []
    @State private var merchantSamplesVersion: Int?

    // MARK: - State

    @State private var showingTimeFilter = false

    /// Guards the HistoryTransactionsList from rendering until onAppear has applied the
    /// current time-filter to the FRC.  Without this guard SwiftUI would construct the
    /// List with all 3,530 unfiltered sections, causing a 10-12 second UI freeze before
    /// the filtered 361-section view could be shown.
    ///
    /// The flag resets automatically because NavigationStack creates a new HistoryView
    /// instance on each push — @State properties start fresh on every navigation.
    @State private var isHistoryListReady = false

    // MARK: - Initial Filters

    let initialCategory: String?
    let initialAccountId: String?

    // MARK: - Localized Keys

    private let todayKey = String(localized: "date.today")
    private let yesterdayKey = String(localized: "date.yesterday")
    private let searchPrompt = String(localized: "search.placeholder")

    // MARK: - Initialization

    init(
        transactionsViewModel: TransactionsViewModel,
        accountsViewModel: AccountsViewModel,
        categoriesViewModel: CategoriesViewModel,
        paginationController: TransactionPaginationController,
        initialCategory: String? = nil,
        initialAccountId: String? = nil
    ) {
        self.transactionsViewModel = transactionsViewModel
        self.accountsViewModel = accountsViewModel
        self.categoriesViewModel = categoriesViewModel
        self.paginationController = paginationController
        self.initialCategory = initialCategory
        self.initialAccountId = initialAccountId
    }

    // MARK: - Body

    var body: some View {
        historyEventContent
            .sheet(isPresented: $filterCoordinator.showingCategoryFilter) {
                CategoryFilterView(
                    expenseCategories: transactionsViewModel.expenseCategories,
                    incomeCategories: transactionsViewModel.incomeCategories,
                    customCategories: categoriesViewModel.customCategories,
                    currentFilter: transactionsViewModel.selectedCategories,
                    onFilterChanged: { newFilter in
                        transactionsViewModel.selectedCategories = newFilter
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingTimeFilter) {
                TimeFilterView(filterManager: timeFilterManager)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $filterCoordinator.showingAccountFilter) {
                AccountFilterView(
                    accounts: accountsViewModel.accounts,
                    selectedAccountId: $filterCoordinator.selectedAccountFilter,
                    balanceCoordinator: accountsViewModel.balanceCoordinator
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        .usageFirstScreen(.history)
    }

    // The observers below used to be one 9-deep `.onChange` chain on `historyContent`.
    // Each modifier wraps the previous one in another generic layer, so the solver had to
    // type-check a 9-level nested type in a single expression — 484 ms for this getter on
    // every build (measured with -warn-long-function-bodies). Split by concern: each
    // computed var type-checks independently and hands the next one an opaque `some View`.
    // Same modifier order, same semantics — see gotchas.md "Large view body".

    private var historyEventContent: some View {
        historyContentWithCacheObservers
            .onChange(of: paginationController.sections.count) { oldCount, newCount in
                historyLogger.debug("🔄 [History] sections.count: \(oldCount)→\(newCount) (totalCount:\(self.paginationController.totalCount))")
            }
            .onDisappear {
                resetFilters()
            }
    }

    /// Observers that only invalidate the per-section expense cache.
    private var historyContentWithCacheObservers: some View {
        historyContentWithFilterObservers
            // Scalar mutation counter, not the 19k-element transactions array.
            .onChange(of: transactionsViewModel.transactionStore?.mutationVersion ?? 0) { _, _ in
                expensesCache.invalidate()
            }
            .onChange(of: transactionsViewModel.appSettings.baseCurrency) { _, _ in
                expensesCache.invalidate()
            }
            // Section totals sum multi-currency tx via convertSync. A late/manual FX-rate
            // refresh bumps currencyRatesVersion but not mutationVersion, so without this
            // a section computed under cold rates stayed stale until a tx mutation
            // (cache audit #10).
            .onChange(of: transactionsViewModel.transactionStore?.currencyRatesVersion ?? 0) { _, _ in
                expensesCache.invalidate()
            }
    }

    /// Observers that re-apply filters to the pagination controller.
    private var historyContentWithFilterObservers: some View {
        historyContent
            .onChange(of: timeFilterManager.currentFilter) { _, _ in
                HapticManager.selection()
                applyFiltersToController()
            }
            .onChange(of: filterCoordinator.selectedAccountFilter) { _, _ in
                filterCoordinator.applyAccountFilter()
                applyFiltersToController()
            }
            .onChange(of: filterCoordinator.searchText) { _, newValue in
                filterCoordinator.applySearch(newValue)
                prepareAmountSearch(for: newValue)
            }
            .onChange(of: filterCoordinator.debouncedSearchText) { _, _ in
                applyFiltersToController()
            }
            // Subscribe to a scalar mutation counter instead of the full `accounts`
            // array — scalar subscription is cheap and doesn't drag the body into
            // the observable-array dependency graph.
            .onChange(of: transactionsViewModel.transactionStore?.accountsMutationVersion ?? 0) { _, _ in
                applyFiltersToController()
            }
            .onChange(of: transactionsViewModel.selectedCategories) { _, _ in
                filterCoordinator.applyCategoryFilterChange()
                applyFiltersToController()
            }
    }

    private var historyContent: some View {
        // Photos-style navigation (spec: 2026-08-26-history-bottom-navigation):
        // the top is ONLY the system nav bar; filters and search live in the
        // system BOTTOM toolbar (the app tab bar is hidden on this screen).
        // History of why nothing interactive may sit at the top: every system
        // `.searchable` nav-drawer variant + a top filter bar broke on iOS 26/27
        // (tap swallowing, forced opaque plate, broken dismiss) — see
        // gotchas.md §searchable drawer and HistoryFilterUITests (run ON DEVICE).
        Group {
            if isHistoryListReady {
                HistoryTransactionsList(
                    paginationController: paginationController,
                    expensesCache: expensesCache,
                    transactionsViewModel: transactionsViewModel,
                    categoriesViewModel: categoriesViewModel,
                    accountsViewModel: accountsViewModel,
                    debouncedSearchText: filterCoordinator.debouncedSearchText,
                    selectedAccountFilter: filterCoordinator.selectedAccountFilter,
                    todayKey: todayKey,
                    yesterdayKey: yesterdayKey
                )
            }
        }
        .navigationTitle(String(localized: "navigation.history"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                AskAssistantToolbarButton(topic: .history)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    showingTimeFilter = true
                } label: {
                    Image(symbol: isTimeFilterActive ? "calendar.badge.clock" : "calendar")
                        .font(AppTypography.h4)
                }
                .tint(isTimeFilterActive ? AppColors.accent : nil)
                .accessibilityLabel(timeFilterManager.currentFilter.displayName)

                Button {
                    filterCoordinator.showingAccountFilter = true
                } label: {
                    Image(symbol: filterCoordinator.selectedAccountFilter != nil
                          ? "wallet.bifold.fill" : "wallet.bifold")
                        .font(AppTypography.h4)
                }
                .tint(filterCoordinator.selectedAccountFilter != nil ? AppColors.accent : nil)
                .accessibilityLabel(String(localized: "filter.allAccounts"))

                Button {
                    filterCoordinator.showingCategoryFilter = true
                } label: {
                    Image(symbol: transactionsViewModel.selectedCategories?.isEmpty == false
                          ? "tag.fill" : "tag")
                        .font(AppTypography.h4)
                }
                .tint(transactionsViewModel.selectedCategories?.isEmpty == false ? AppColors.accent : nil)
                .accessibilityLabel(String(localized: "filter.allCategories"))
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            // System search lives in the bottom bar (Photos pattern). All search
            // UI/behavior is the system's — custom search is banned in this repo.
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
        }
        // `.controlSize(.large)` scales the bottom-bar capsules up to the main
        // tab bar's height; `.minimize` collapses the search to a prominent
        // loupe-icon button (Photos-style) instead of an inline compact field.
        .controlSize(.large)
        .searchable(
            text: $filterCoordinator.searchText,
            isPresented: $filterCoordinator.isSearchActive,
            prompt: searchPrompt
        )
        .searchToolbarBehavior(.minimize)
        // DesignKit's recent queries and suggestions in the system's suggestion list.
        .modifier(HistorySearchSuggestions(
            text: $filterCoordinator.searchText,
            categories: categoriesViewModel.customCategories,
            subcategories: categoriesViewModel.subcategories,
            merchantSamples: merchantSamples
        ))
        .task(id: merchantSamplesKey) {
            await refreshMerchantSamples(version: merchantSamplesKey)
        }
        .onAppear {
            handleOnAppear()
        }
    }

    /// Whether the period filter differs from the "no filtering" default.
    private var isTimeFilterActive: Bool {
        timeFilterManager.currentFilter.preset != .allTime
    }

    // MARK: - Private Methods

    private func setupInitialFilters() {
        if let category = initialCategory {
            historyLogger.debug("🎯 [History] setupInitialFilters — setting category: \(category)")
            transactionsViewModel.selectedCategories = [category]
        } else {
            historyLogger.debug("🎯 [History] setupInitialFilters — clearing categories (initialCategory is nil)")
            transactionsViewModel.selectedCategories = nil
        }
    }

    private func handleOnAppear() {
        setupInitialFilters()
        let t0 = CACurrentMediaTime()
        let sectionCount = paginationController.sections.count
        let totalCount = paginationController.totalCount
        // 📌 KEY: The gap between [HistoryList] body log and this onAppear log
        //    = time SwiftUI spent constructing/rendering the initial List.
        //    If sections.count here != sections.count in [HistoryList] body, the
        //    filter was applied mid-render (unusual). If it matches, the freeze
        //    is the time from body-log to this log.
        historyLogger.debug("👁️  [History] onAppear — FRC sections:\(sectionCount) totalCount:\(totalCount) allTx:\(self.transactionsViewModel.allTransactions.count) t:\(String(format: "%.3f", t0))")
        if sectionCount == 0 {
            historyLogger.debug("⚠️  [History] onAppear — paginationController has NO sections yet (FRC not ready or empty db)")
        }

        PerformanceProfiler.start("HistoryView.onAppear")

        // Set initial account filter
        filterCoordinator.setInitialAccountFilter(initialAccountId)

        // Sync debounced search with current search
        filterCoordinator.debouncedSearchText = filterCoordinator.searchText

        // Apply current filters to the FRC controller
        applyFiltersToController()

        // Filter is now applied (e.g., 361 sections for "This Year").
        // Setting this flag tells the body to swap Color.clear for HistoryTransactionsList.
        // SwiftUI will render the filtered list on the very next frame — no 3,530-section freeze.
        isHistoryListReady = true

        let t1 = CACurrentMediaTime()
        historyLogger.debug("👁️  [History] onAppear DONE in \(String(format: "%.0f", (t1-t0)*1000))ms — sections now:\(self.paginationController.sections.count) isReady:true")

        PerformanceProfiler.end("HistoryView.onAppear")
    }

    /// Forwards current filter state to the FRC-based pagination controller.
    /// The FRC handles predicate updates and triggers `controllerDidChangeContent`
    /// which rebuilds `sections` — no manual grouping/sorting needed.
    ///
    /// Uses batchUpdateFilters() to apply all four filter values atomically,
    /// preventing 4× redundant rebuildSections() calls.
    private func applyFiltersToController() {
        let t0 = CACurrentMediaTime()
        PerformanceProfiler.start("HistoryView.applyFiltersToController")

        let hasFilters = filterCoordinator.selectedAccountFilter != nil ||
                        !filterCoordinator.debouncedSearchText.isEmpty ||
                        transactionsViewModel.selectedCategories != nil
        historyLogger.debug("🔎 [History] applyFiltersToController — hasFilters:\(hasFilters) search:'\(self.filterCoordinator.debouncedSearchText)' account:\(self.filterCoordinator.selectedAccountFilter ?? "nil") category:\(self.transactionsViewModel.selectedCategories?.first ?? "nil")")

        // Resolve date range — allTime maps to a sentinel range that is functionally
        // equivalent to no predicate (nil), so we pass nil in that case.
        let timeFilter = timeFilterManager.currentFilter
        let resolvedDateRange: (start: Date, end: Date)?
        if timeFilter.preset == .allTime {
            resolvedDateRange = nil
        } else {
            let range = timeFilter.dateRange()
            resolvedDateRange = (start: range.start, end: range.end)
        }
        historyLogger.debug("🔎 [History] timeFilter=.\(timeFilter.preset.rawValue) resolvedDateRange=\(resolvedDateRange != nil ? "set" : "nil→allTime(no predicate)")")

        // Resolve transaction IDs whose linked subcategories match the search query —
        // FRC predicate can't traverse TransactionSubcategoryLinkEntity (no inverse),
        // so we do an in-memory join here and pass the matching IDs to the controller.
        let matchedSubcategoryTxIds = resolveSubcategoryMatchingTxIds(
            query: filterCoordinator.debouncedSearchText
        )
        let matchedAmountTxIds = resolveAmountMatchingTxIds(
            query: filterCoordinator.debouncedSearchText
        )
        // Both feed the predicate's `id IN %@` OR clause. nil → no id-based matches.
        let matchedTxIds = unionOptionalSets(matchedSubcategoryTxIds, matchedAmountTxIds)

        // Single atomic update — triggers exactly one performFetch + rebuildSections
        // instead of four (one per property assignment).
        paginationController.batchUpdateFilters(
            searchQuery: filterCoordinator.debouncedSearchText,
            searchMatchedTransactionIds: .some(matchedTxIds),
            selectedAccountId: .some(filterCoordinator.selectedAccountFilter),
            selectedCategoryNames: .some(transactionsViewModel.selectedCategories),
            dateRange: .some(resolvedDateRange)
        )

        let t1 = CACurrentMediaTime()
        historyLogger.debug("🔎 [History] applyFiltersToController DONE in \(String(format: "%.0f", (t1-t0)*1000))ms — sections:\(self.paginationController.sections.count)")

        PerformanceProfiler.end("HistoryView.applyFiltersToController")
    }

    private func resetFilters() {
        historyLogger.debug("🔁 [History] resetFilters() (onDisappear) — clearing user filters (keeping dateRange)")
        filterCoordinator.reset()
        transactionsViewModel.selectedCategories = nil
        // Clear user-driven filters (search, account, category, type) but NOT dateRange.
        // dateRange is always re-derived from timeFilterManager.currentFilter in the
        // next handleOnAppear() → applyFiltersToController().  Keeping it here means:
        //   • FRC retains the filtered set (~361 sections) instead of resetting to 18k/3530
        //   • The 17ms full-table re-fetch on every disappear is eliminated
        //   • On the next open the predicate deduplication guard skips the fetch entirely
        //     (if the time filter hasn't changed), so History opens in 0ms additional work
        paginationController.batchUpdateFilters(
            searchQuery: "",
            searchMatchedTransactionIds: .some(nil),
            selectedAccountId: .some(nil),
            selectedCategoryNames: .some(nil),
            selectedType: .some(nil)
            // dateRange: intentionally NOT reset — see comment above
        )
    }

    /// Resolves transaction IDs whose linked subcategories contain the search text.
    /// Returns nil for empty queries (no filter applied) or when no subcategory matches.
    /// Case-insensitive to match the FRC predicate's `[cd]` semantics.
    private func resolveSubcategoryMatchingTxIds(query: String) -> Set<String>? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let needle = trimmed.lowercased()

        let matchingSubIds = Set(
            categoriesViewModel.subcategories
                .lazy
                .filter { $0.name.lowercased().contains(needle) }
                .map(\.id)
        )
        guard !matchingSubIds.isEmpty else { return nil }

        return Set(
            categoriesViewModel.transactionSubcategoryLinks
                .lazy
                .filter { matchingSubIds.contains($0.subcategoryId) }
                .map(\.transactionId)
        )
    }

    /// Resolves transaction IDs whose amount's canonical decimal string *starts with*
    /// the typed digits — so "15" finds 15, 150, 1500, 15.50 (prefix, not contains).
    /// Returns nil for empty or non-numeric queries (so text searches skip the match).
    /// Accepts a comma as a decimal separator (RU keyboards).
    ///
    /// Reads `TransactionAmountSearch`'s index (binary search over the distinct amount
    /// strings) instead of formatting all ~19k amounts with `String(format:)` on the
    /// main actor per debounced keystroke. Same ids (`TransactionAmountSearchTests`).
    private func resolveAmountMatchingTxIds(query: String) -> Set<String>? {
        guard let needle = TransactionAmountSearch.needle(from: query),
              let store = transactionsViewModel.transactionStore else { return nil }
        let matched = amountSearch.matchingIds(
            needle: needle,
            version: amountSearchVersion(of: store)
        ) { store.transactions }
        return matched.isEmpty ? nil : matched
    }

    /// Builds the amount index off the main actor as soon as the typed text is a number,
    /// so it is ready when the debounced search applies 300 ms later.
    private func prepareAmountSearch(for query: String) {
        guard TransactionAmountSearch.needle(from: query) != nil,
              let store = transactionsViewModel.transactionStore else { return }
        amountSearch.prepare(transactions: store.transactions, version: amountSearchVersion(of: store))
    }

    /// Frequent merchants are found when the search opens, again only after a transaction
    /// changed; nil while the search is closed.
    private var merchantSamplesKey: Int? {
        guard filterCoordinator.isSearchActive,
              let store = transactionsViewModel.transactionStore else { return nil }
        // `mutationVersion` is @ObservationIgnored: the count is what re-evaluates the key.
        _ = store.transactions.count
        return store.mutationVersion
    }

    /// The merchants of 3+ transactions, most frequent first, found off the main actor.
    private func refreshMerchantSamples(version: Int?) async {
        guard let version, version != merchantSamplesVersion,
              let store = transactionsViewModel.transactionStore else { return }
        let transactions = store.transactions
        let samples = await Task.detached(priority: .utility) {
            Array(MerchantLogoResolver.frequentMerchants(
                in: transactions,
                minimumVisits: MerchantLogoResolver.frequentVisits
            ).prefix(100))
        }.value
        guard !Task.isCancelled else { return }
        merchantSamples = samples
        merchantSamplesVersion = version
    }

    /// The transaction set the amount index is built from: any add, edit or delete
    /// bumps `mutationVersion`; the count also covers a full reload.
    private func amountSearchVersion(of store: TransactionStore) -> TransactionAmountSearch.Cache.Version {
        TransactionAmountSearch.Cache.Version(
            mutationVersion: store.mutationVersion,
            transactionCount: store.transactions.count
        )
    }

    /// Union of two optional id sets. nil when both are nil; otherwise the union of
    /// whichever are present (each input is already nil-when-empty).
    private func unionOptionalSets(_ a: Set<String>?, _ b: Set<String>?) -> Set<String>? {
        switch (a, b) {
        case (nil, nil): return nil
        case let (x?, nil): return x
        case let (nil, y?): return y
        case let (x?, y?): return x.union(y)
        }
    }
}

// MARK: - Previews

#Preview("History View") {
    let coordinator = AppCoordinator()
    NavigationStack {
        HistoryView(
            transactionsViewModel: coordinator.transactionsViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            paginationController: coordinator.transactionPaginationController
        )
        .environment(TimeFilterManager())
    }
}

#Preview("Deep Link — Category") {
    let coordinator = AppCoordinator()
    NavigationStack {
        HistoryView(
            transactionsViewModel: coordinator.transactionsViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            paginationController: coordinator.transactionPaginationController,
            initialCategory: coordinator.categoriesViewModel.customCategories.first?.name
        )
        .environment(TimeFilterManager())
    }
}

#Preview("Deep Link — Account") {
    let coordinator = AppCoordinator()
    NavigationStack {
        HistoryView(
            transactionsViewModel: coordinator.transactionsViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            paginationController: coordinator.transactionPaginationController,
            initialAccountId: coordinator.accountsViewModel.accounts.first?.id
        )
        .environment(TimeFilterManager())
    }
}
