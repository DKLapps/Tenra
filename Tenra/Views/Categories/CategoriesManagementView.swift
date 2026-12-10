//
//  CategoriesManagementView.swift
//  Tenra
//
//  Created on 2024
//

import SwiftUI
import os.log

private let logger = Logger(subsystem: "Tenra", category: "CategoriesManagementView")

struct CategoriesManagementView: View {
    let categoriesViewModel: CategoriesViewModel
    let transactionsViewModel: TransactionsViewModel
    /// Set when Ten's "create" button opened this list (AssistantRoute.create): the form for a
    /// new one opens once, through the list's own add path and the type it names, with these fields.
    var adding: AgentFormPrefill? = nil
    @State private var startedAdding = false
    @Environment(\.dismiss) var dismiss
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(AppCoordinator.self) private var appCoordinator
    @State private var selectedType: TransactionType = .expense
    @State private var showingAddCategory = false
    @State private var editingCategory: CustomCategory?
    @State private var categoryToDelete: CustomCategory?
    @State private var showingDeleteDialog = false
    @State private var navigatingCategory: CustomCategory?
    @State private var mode: CardListMode = .browsing
    @State private var selection: Set<String> = []
    @State private var showingBulkDeleteDialog = false

    @Namespace private var categoryNamespace

    /// Pre-computed snapshots, refreshed only when an upstream observable scalar
    /// (categories mutation version, transactions mutation version, fx rates,
    /// segmented type) actually changes. This prevents the body from doing the
    /// O(N_cat × N_tx) walk that caused the post-budget-set lag.
    @State private var budgetProgressMap: [String: BudgetProgress] = [:]
    @State private var filteredCategories: [CustomCategory] = []

    /// Scalar refresh key for the snapshot rebuild.
    private struct CategoryListKey: Equatable {
        let categoriesVersion: Int
        let mutationVersion: Int
        let ratesVersion: Int
        let baseCurrency: String
        let type: TransactionType
    }

    private var listKey: CategoryListKey {
        CategoryListKey(
            categoriesVersion: transactionStore.categoriesMutationVersion,
            mutationVersion: transactionStore.mutationVersion,
            ratesVersion: transactionStore.currencyRatesVersion,
            baseCurrency: transactionsViewModel.appSettings.baseCurrency,
            type: selectedType
        )
    }

    /// Rebuild the cached snapshots. Both passes are O(N_categories) — they read
    /// pre-aggregated totals via CategoryBudgetService (O(≤31) hashmap lookups
    /// per category) instead of scanning all transactions.
    private func rebuildCategorySnapshots() {
        let sorted = transactionStore.categories
            .filter { $0.type == selectedType }
            .sorted { cat1, cat2 in
                switch (cat1.order, cat2.order) {
                case let (a?, b?): return a < b
                case (_?, nil):    return true
                case (nil, _?):    return false
                default:           return cat1.name < cat2.name
                }
            }
        filteredCategories = sorted

        var map: [String: BudgetProgress] = [:]
        map.reserveCapacity(sorted.count)
        for category in sorted where category.type == .expense {
            if let progress = categoriesViewModel.budgetProgress(for: category) {
                map[category.id] = progress
            }
        }
        budgetProgressMap = map
    }

    // MARK: - Methods

    /// A drag in DesignKit's `CardList` reports an `IndexSet` + offset, as `List`'s `onMove`.
    private func moveCategory(from source: IndexSet, to destination: Int) {
        var updatedCategories = filteredCategories
        updatedCategories.move(fromOffsets: source, toOffset: destination)
        // The snapshot moves at once, so the card follows the finger; the store keeps it.
        filteredCategories = updatedCategories
        applyReorder(orderedIds: updatedCategories.map { $0.id })
    }

    /// Atomic reorder + single CoreData persist; was N× saveCategoriesSync.
    private func applyReorder(orderedIds: [String]) {
        transactionStore.reorderCategories(orderedIds: orderedIds)
    }

    // MARK: - List

    /// A card per category (DesignKit 8.0.0's `CardList`): a tap opens it, a long press shows
    /// Edit and Delete; the toolbar selects several to delete and changes the order by dragging.
    private var categoriesList: some View {
        ScrollView {
            // A tap anywhere on a card opens it (DesignKit 8.5.0's `onOpen`), its padding too.
            CardList(filteredCategories, mode: mode, selection: $selection, onMove: moveCategory, onOpen: { navigatingCategory = $0 }) { category in
                categoryCard(category)
            }
            .screenPadding()
            .padding(.vertical, AppSpacing.md)
        }
    }

    private func categoryCard(_ category: CustomCategory) -> some View {
        CategoryRow(
            category: category,
            isDefault: false,
            budgetProgress: budgetProgressMap[category.id],
            currency: transactionsViewModel.appSettings.baseCurrency,
            onEdit: nil,
            transitionSourceID: category.id,
            transitionNamespace: categoryNamespace
        )
        .equatable()
        .contextMenu {
            Button {
                editingCategory = category
            } label: {
                Label(String(localized: "button.edit"), symbol: "pencil")
            }

            Button(role: .destructive) {
                HapticManager.warning()
                categoryToDelete = category
                showingDeleteDialog = true
            } label: {
                Label(String(localized: "button.delete"), symbol: "trash")
            }
        }
    }

    /// Empty state is gated on the **source of truth** (store.categories), not
    /// on `filteredCategories` which is a @State snapshot populated by `.task(id:)`.
    /// Otherwise the very first body render shows EmptyState for one frame
    /// before the task fires — a visible flash on every open.
    /// O(N_cat) check, N_cat ≤ ~30. Subscribes to `categories` which triggers
    /// .task via listKey on changes — correct behaviour.
    private var hasCategoriesForCurrentType: Bool {
        transactionStore.categories.contains { $0.type == selectedType }
    }

    var body: some View {
        Group {
            if !hasCategoriesForCurrentType {
                EmptyState(
                    icon: "folder",
                    title: String(localized: "emptyState.noCategories"),
                    description: String(localized: "category.emptyDescription"),
                    actionTitle: String(localized: "modal.newCategory"),
                    action: {
                        showingAddCategory = true
                    }
                )
            } else {
                categoriesList
            }
        }
        .animation(AppAnimation.contentSpring, value: selectedType)
        .navigationTitle(String(localized: "navigation.categories"))
        .navigationBarTitleDisplayMode(.large)
        .task(id: listKey) { rebuildCategorySnapshots() }
        // DesignKit 8.0.0: the same toolbar on every list.
        .cardListToolbar(
            mode: $mode,
            selection: $selection,
            allIDs: filteredCategories.map(\.id),
            addLabel: String(localized: "modal.newCategory"),
            onAdd: { showingAddCategory = true },
            onDeleteSelected: { showingBulkDeleteDialog = true }
        )
        // The picker as a bar under the navigation bar: the bar's soft edge goes on under it, so
        // the rows blur under both (a safeAreaInset has no edge effect of its own). Named:
        // built with Xcode 27 the edge as it comes is hard (DesignKit 5.1.0).
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) {
            SegmentedPicker(
                title: "",
                selection: $selectedType,
                options: [
                    (label: String(localized: "transactionType.expense"), value: TransactionType.expense),
                    (label: String(localized: "transactionType.income"), value: TransactionType.income)
                ]
            )
            .screenPadding()
            .padding(.vertical, AppSpacing.md)
            .onChange(of: selectedType) { _, _ in
                HapticManager.selection()
                selection.removeAll()
            }
        }
        .navigationDestination(item: $navigatingCategory) { category in
            CategoryDetailView(
                transactionStore: transactionStore,
                transactionsViewModel: transactionsViewModel,
                categoriesViewModel: categoriesViewModel,
                accountsViewModel: appCoordinator.accountsViewModel,
                category: category
            )
            .navigationTransition(.zoom(sourceID: category.id, in: categoryNamespace))
        }
        .task {
            // Ten's button: straight into the form, once.
            guard adding != nil, !startedAdding else { return }
            startedAdding = true
            // After the push that brought this list, or the sheet is dropped.
            try? await Task.sleep(for: .milliseconds(450))
            if adding?.income == true { selectedType = .income }
            showingAddCategory = true
        }
        .sheet(isPresented: $showingAddCategory) {
            CategoryEditView(
                categoriesViewModel: categoriesViewModel,
                transactionsViewModel: transactionsViewModel,
                category: nil,
                type: selectedType,
                onSave: { category in
                    HapticManager.success()
                    categoriesViewModel.addCategory(category)
                    transactionsViewModel.invalidateCaches()
                    showingAddCategory = false
                },
                onCancel: { showingAddCategory = false },
                prefill: adding
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingCategory) { category in
            CategoryEditView(
                categoriesViewModel: categoriesViewModel,
                transactionsViewModel: transactionsViewModel,
                category: category,
                type: category.type,
                onSave: { updatedCategory in
                    HapticManager.success()
                    categoriesViewModel.updateCategory(updatedCategory)
                    transactionsViewModel.invalidateCaches()
                    editingCategory = nil
                },
                onCancel: { editingCategory = nil }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .alert(
            String(format: String(localized: "bulk.deleteCategories.title"), selection.count),
            isPresented: $showingBulkDeleteDialog
        ) {
            Button(String(localized: "button.cancel"), role: .cancel) {}
            Button(String(localized: "bulk.deleteCategories.onlyCategories"), role: .destructive) {
                let ids = selection
                Task {
                    await categoriesViewModel.deleteCategories(ids, deleteTransactions: false)
                    transactionsViewModel.clearAndRebuildAggregateCache()
                }
                withAnimation(AppAnimation.contentSpring) {
                    selection.removeAll()
                    mode = .browsing
                }
            }
            Button(String(localized: "bulk.deleteCategories.withTransactions"), role: .destructive) {
                let ids = selection
                Task {
                    await categoriesViewModel.deleteCategories(ids, deleteTransactions: true)
                    transactionsViewModel.recalculateAccountBalances()
                    transactionsViewModel.clearAndRebuildAggregateCache()
                }
                withAnimation(AppAnimation.contentSpring) {
                    selection.removeAll()
                    mode = .browsing
                }
            }
        } message: {
            Text(String(localized: "bulk.deleteCategories.message"))
        }
        .alert(String(localized: "category.deleteTitle"), isPresented: $showingDeleteDialog, presenting: categoryToDelete) { category in
            Button(String(localized: "button.cancel"), role: .cancel) {
                categoryToDelete = nil
            }
            Button(String(localized: "category.deleteOnlyCategory"), role: .destructive) {
                HapticManager.warning()

                // Delete category (transactions keep the category name as string)
                categoriesViewModel.deleteCategory(category, deleteTransactions: false)


                // CRITICAL: Clear and rebuild aggregate cache to remove deleted category entity
                // Even though transactions remain, we need to rebuild so the category disappears from UI
                transactionsViewModel.clearAndRebuildAggregateCache()

                categoryToDelete = nil
            }
            Button(String(localized: "category.deleteCategoryAndTransactions"), role: .destructive) {
                HapticManager.warning()

                let categoryName = category.name
                let categoryType = category.type

                guard let store = transactionsViewModel.transactionStore else {
                    logger.error("transactionStore nil — cannot delete transactions for '\(categoryName, privacy: .private)'")
                    categoriesViewModel.deleteCategory(category, deleteTransactions: true)
                    categoryToDelete = nil
                    return
                }

                // deleteTransactions goes through TransactionStore.apply()
                // so aggregates, cache, and persistence are all updated correctly.
                // deleteCategory runs AFTER await so CategoryAggregateService can still
                // find the entity during per-transaction aggregate maintenance.
                Task {
                    await store.deleteTransactions(forCategoryName: categoryName, type: categoryType)
                    categoriesViewModel.deleteCategory(category, deleteTransactions: true)
                    transactionsViewModel.recalculateAccountBalances()
                    transactionsViewModel.clearAndRebuildAggregateCache()
                }

                categoryToDelete = nil
            }
        } message: { category in
            Text(String(format: String(localized: "category.deleteMessage"), category.name))
        }
    }
}

// MARK: - Previews

#Preview("Categories Management") {
    let coordinator = AppCoordinator()
    NavigationStack {
        CategoriesManagementView(
            categoriesViewModel: coordinator.categoriesViewModel,
            transactionsViewModel: coordinator.transactionsViewModel
        )
    }
}

#Preview("Categories Management - Empty") {
    let coordinator = AppCoordinator()
    // ✅ CATEGORY REFACTORING: Use updateCategories for controlled mutation
    coordinator.categoriesViewModel.updateCategories([])

    return NavigationStack {
        CategoriesManagementView(
            categoriesViewModel: coordinator.categoriesViewModel,
            transactionsViewModel: coordinator.transactionsViewModel
        )
    }
}

#Preview("Category Row") {
    let sampleCategory = CustomCategory(
        id: "preview",
        name: "Food",
        iconSource: .sfSymbol("fork.knife"),
        colorHex: "#3b82f6",
        type: .expense,
        budgetAmount: 10000,
        budgetPeriod: .monthly,
        budgetResetDay: 1
    )

    List {
        CategoryRow(
            category: sampleCategory,
            isDefault: false,
            budgetProgress: nil,
            currency: "KZT",
            onEdit: {}
        )
        .padding(.vertical, AppSpacing.xs)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowSeparator(.hidden)
    }
    .listStyle(PlainListStyle())
}
