//
//  TransactionCategoryPickerView.swift
//  Tenra
//
//  Category grid for creating transactions.
//  Tap a category → opens TransactionAddModal.
//  Refactored to follow Props + Callbacks pattern with zero ViewModel dependencies.
//

import SwiftUI

/// A category handed to the picker from outside, and where from (`entry_source`).
struct ExternalCategory: Equatable {
    let name: String
    let source: UsageEntrySource
}

// MARK: - TransactionCategoryPickerView

struct TransactionCategoryPickerView: View {

    // MARK: - Coordinator

    @State private var coordinator: TransactionCategoryPickerCoordinator

    /// An expense category to open the add form for, set from outside (a widget's category or
    /// Ten's first-entry card on Home); cleared once opened.
    @Binding private var externalSelection: ExternalCategory?

    // MARK: - Environment

    @Environment(TimeFilterManager.self) private var timeFilterManager

    /// Where the open form's category came from: a tap in the grid, or outside.
    @State private var selectionSource = UsageEntrySource.grid

    // MARK: - Initialization

    init(
        transactionsViewModel: TransactionsViewModel,
        categoriesViewModel: CategoriesViewModel,
        accountsViewModel: AccountsViewModel,
        transactionStore: TransactionStore,
        timeFilterManager: TimeFilterManager,
        externalSelection: Binding<ExternalCategory?> = .constant(nil)
    ) {
        _externalSelection = externalSelection
        _coordinator = State(initialValue: TransactionCategoryPickerCoordinator(
            transactionsViewModel: transactionsViewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            transactionStore: transactionStore,
            timeFilterManager: timeFilterManager
        ))
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            CategoryGridView(
                categories: coordinator.categories,
                baseCurrency: coordinator.baseCurrency,
                gridColumns: nil, // Adaptive
                onCategoryTap: { category, type in
                    selectionSource = .grid
                    coordinator.handleCategorySelected(category, type: type)
                },
                emptyStateAction: coordinator.handleAddCategory
            )
        }
        // A plain push, no zoom out of the category's icon: a zoom closes by a swipe from anywhere,
        // and nothing holds it, so a miss beside the account cards lost the typed amount.
        // Push the add-transaction form into the surrounding NavigationStack instead
        // of presenting it as a sheet — this avoids the modal-on-pushed-view scroll bug
        // when the picker itself is a navigationDestination (account/category details).
        .navigationDestination(item: $coordinator.activeSelection) { selection in
            addTransactionDestination(for: selection.category, type: selection.type)
        }
        .sheet(isPresented: $coordinator.showingAddCategory) {
            categoryEditSheet
        }
        .onChange(of: externalSelection, initial: true) { _, category in
            guard let category else { return }
            externalSelection = nil
            selectionSource = category.source
            coordinator.handleCategorySelected(category.name, type: .expense)
        }
        // Recompute the display snapshot off-MainActor whenever an input changes
        // (`RefreshKey`: period bounds, transactions, categories, rates, base currency,
        // the day). First fire (implicit on appear) replaces the synchronous `total = 0`
        // seed produced in the coordinator's init with real per-category amounts.
        .task(id: coordinator.refreshKey) {
            await coordinator.recompute()
        }
    }

    // MARK: - Destinations

    private func addTransactionDestination(for category: String, type: TransactionType) -> some View {
        TransactionAddModal(
            category: category,
            type: type,
            currency: coordinator.baseCurrency,
            accounts: coordinator.accounts,
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            transactionStore: coordinator.transactionStore,
            usageSource: selectionSource,
            onDismiss: coordinator.dismissModal
        )
        .environment(timeFilterManager)
    }

    private var categoryEditSheet: some View {
        CategoryEditView(
            categoriesViewModel: coordinator.categoriesViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            category: nil,
            type: .expense,
            onSave: coordinator.handleCategoryAdded,
            onCancel: { coordinator.showingAddCategory = false }
        )
    }
}

// MARK: - Preview

#Preview {
    let coordinator = AppCoordinator()
    let tfm = TimeFilterManager()
    TransactionCategoryPickerView(
        transactionsViewModel: coordinator.transactionsViewModel,
        categoriesViewModel: coordinator.categoriesViewModel,
        accountsViewModel: coordinator.accountsViewModel,
        transactionStore: coordinator.transactionStore,
        timeFilterManager: tfm
    )
    .environment(tfm)
}
