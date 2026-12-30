//
//  TransactionCard.swift
//  Tenra
//
//  Interactive transaction row: tap → edit sheet, long press → edit, delete, stop or resume the
//  recurring series (DesignKit 8.0.0: no swipe actions).
//  Thin wrapper over `TransactionCardView` (pure UI). Resolves recurring-series state
//  from `TransactionStore` and subcategories from `CategoriesViewModel`.
//
//  For read-only / selection UIs use `TransactionCardView` directly — it has no env
//  dependencies and no side effects.
//

import SwiftUI

struct TransactionCard: View, Equatable {
    let transaction: Transaction
    let currency: String
    let styleData: CategoryStyleData
    let sourceAccount: Account?
    let targetAccount: Account?
    let viewModel: TransactionsViewModel?
    let categoriesViewModel: CategoriesViewModel?
    let accountsViewModel: AccountsViewModel?
    let balanceCoordinator: BalanceCoordinator?
    /// An action of the screen the card is on, first in its long-press menu (To review's
    /// "Correct").
    let menuAction: MenuAction?

    struct MenuAction {
        let title: String
        let systemImage: String
        let action: () -> Void
    }

    /// Equatable compares only the inputs that affect what the body renders.
    /// ViewModels are deliberately excluded — they're @Observable reference types
    /// whose own change-tracking already triggers re-renders through SwiftUI's
    /// dependency graph. Comparing them by reference identity here would either
    /// over-invalidate (every ViewModel mutation re-renders every visible card)
    /// or short-circuit incorrectly. The card reads ViewModels only inside event
    /// handlers (delete, stop recurring) — not inside the body's data path.
    static func == (lhs: TransactionCard, rhs: TransactionCard) -> Bool {
        lhs.transaction == rhs.transaction
            && lhs.currency == rhs.currency
            && lhs.styleData == rhs.styleData
            && lhs.sourceAccount == rhs.sourceAccount
            && lhs.targetAccount == rhs.targetAccount
    }

    @State private var showingStopRecurringConfirmation = false
    @State private var showingDeleteConfirmation = false
    @State private var showingEditModal = false
    @State private var showingDeleteError = false
    @State private var deleteErrorMessage = ""
    @State private var showingResumeError = false
    @State private var resumeErrorMessage = ""

    @Environment(TransactionStore.self) private var transactionStore

    /// Settings › Appearance and formats › "Merchant logos" (on by default).
    @AppStorage(MerchantLogoStore.enabledKey) private var showsMerchantLogos = true

    init(
        transaction: Transaction,
        currency: String,
        styleData: CategoryStyleData,
        sourceAccount: Account? = nil,
        targetAccount: Account? = nil,
        viewModel: TransactionsViewModel? = nil,
        categoriesViewModel: CategoriesViewModel? = nil,
        accountsViewModel: AccountsViewModel? = nil,
        balanceCoordinator: BalanceCoordinator? = nil,
        menuAction: MenuAction? = nil
    ) {
        self.transaction = transaction
        self.currency = currency
        self.styleData = styleData
        self.sourceAccount = sourceAccount
        self.targetAccount = targetAccount
        self.viewModel = viewModel
        self.categoriesViewModel = categoriesViewModel
        self.accountsViewModel = accountsViewModel
        self.balanceCoordinator = balanceCoordinator
        self.menuAction = menuAction
    }

    private var isFutureDate: Bool {
        TransactionDisplayHelper.isFutureDate(transaction.date)
    }

    /// Single source of truth for the optional linked series — resolved ONCE per body
    /// re-eval. Was previously 5 separate dict lookups (subscriptionIconSource +
    /// showRecurringBadge + isSeriesActive + 2× swipe actions).
    private var linkedRecurringSeries: RecurringSeries? {
        guard let seriesId = transaction.recurringSeriesId else { return nil }
        return transactionStore.seriesById[seriesId]
    }

    private var linkedSubcategories: [Subcategory] {
        categoriesViewModel?.getSubcategoriesForTransaction(transaction.id) ?? []
    }

    var body: some View {
        // Hoist the lookup once — 5 downstream consumers (icon, badge, menu Stop, menu Resume,
        // alert binding) all read from the same `series` value below.
        let series = linkedRecurringSeries
        let isSeriesActive = series?.isActive ?? false
        // Icon precedence for the row's main glyph (consumed via `subscriptionIconSource`):
        //   1. linked subscription series logo (Netflix, Spotify, etc.)
        //   2. loan-account logo for loan-payment / early-repayment rows so the
        //      bank/loan brand surfaces in History instead of the generic
        //      "Loan Payment" category symbol (loan account == `targetAccount`).
        //   3. the merchant's logo for an expense or income, once MerchantLogoStore found a
        //      real one (Settings switch); the category stays the row's title.
        // Falls back to the category icon resolved inside `TransactionCardView`.
        let loanIconSource: IconSource? = {
            switch transaction.type {
            case .loanPayment, .loanEarlyRepayment:
                return targetAccount?.iconSource
            default:
                return nil
            }
        }()
        let isMerchantRow = transaction.type == .expense || transaction.type == .income
        let merchantIconSource: IconSource? = showsMerchantLogos && isMerchantRow
            ? MerchantLogoStore.shared.iconSource(forDescription: transaction.description)
            : nil
        // The name the user gave the merchant, instead of the bank's text.
        let merchantName: String? = isMerchantRow
            ? MerchantLogoStore.shared.customName(forDescription: transaction.description)
            : nil
        let seriesIconSource: IconSource? = series?.kind == .subscription ? series?.iconSource : nil
        let subscriptionIconSource: IconSource? = seriesIconSource ?? loanIconSource ?? merchantIconSource
        let showRecurringBadge = transaction.recurringSeriesId != nil && isFutureDate && isSeriesActive

        return Button {
            HapticManager.selection()
            showingEditModal = true
        } label: {
            TransactionCardView(
                transaction: transaction,
                currency: currency,
                styleData: styleData,
                sourceAccount: sourceAccount,
                targetAccount: targetAccount,
                subscriptionIconSource: subscriptionIconSource,
                showRecurringBadge: showRecurringBadge,
                linkedSubcategories: linkedSubcategories,
                note: merchantName
            )
        }
        // `.bounce` gives the row a subtle press-scale — this card renders inside a
        // LazyVStack (not a List), so there is no system row highlight otherwise.
        .buttonStyle(.bounce)
        // DesignKit 8.0.0's one set of actions: a tap edits, a long press shows Edit, the
        // recurring series' action and Delete; no swipe actions.
        .contextMenu {
            if let menuAction {
                Button(action: menuAction.action) {
                    Label(menuAction.title, symbol: menuAction.systemImage)
                }
                Divider()
            }

            Button {
                HapticManager.selection()
                showingEditModal = true
            } label: {
                Label(String(localized: "button.edit"), symbol: "pencil")
            }

            // The series' action is named by what it does ("Stop recurring"), as the alert's
            // button; Delete closes the menu after a divider, as on every other menu.
            if isSeriesActive {
                Button {
                    showingStopRecurringConfirmation = true
                } label: {
                    Label(String(localized: "transaction.stopRecurring.confirm"), symbol: "stop.circle")
                }
            }

            if !isSeriesActive, series != nil {
                Button {
                    HapticManager.selection()
                    Task { await resumeRecurringSeries() }
                } label: {
                    Label(String(localized: "transaction.resumeRecurring", defaultValue: "Resume"), symbol: "play.circle")
                }
            }

            Divider()

            Button(role: .destructive) {
                HapticManager.warning()
                showingDeleteConfirmation = true
            } label: {
                Label(String(localized: "button.delete"), symbol: "trash")
            }
        }
        .accessibilityAction(named: Text(String(localized: "button.delete"))) {
            showingDeleteConfirmation = true
        }
        .alert(String(localized: "transaction.stopRecurring.title"), isPresented: $showingStopRecurringConfirmation) {
            Button(String(localized: "button.cancel"), role: .cancel) {}
            Button(String(localized: "transaction.stopRecurring.confirm"), role: .destructive) {
                HapticManager.warning()
                if let viewModel = viewModel, let seriesId = transaction.recurringSeriesId {
                    viewModel.stopRecurringSeriesAndCleanup(seriesId: seriesId, transactionDate: transaction.date)
                }
            }
        } message: {
            Text(String(localized: "transaction.stopRecurring.message"))
        }
        .alert(
            String(localized: "transaction.deleteConfirmation.title"),
            isPresented: $showingDeleteConfirmation
        ) {
            Button(String(localized: "button.cancel"), role: .cancel) {}
            Button(String(localized: "button.delete"), role: .destructive) {
                Task {
                    do {
                        try await transactionStore.delete(transaction)
                        HapticManager.success()
                    } catch {
                        deleteErrorMessage = error.localizedDescription
                        showingDeleteError = true
                        HapticManager.error()
                    }
                }
            }
        }
        .alert(String(localized: "error.generic.title", defaultValue: "Error"), isPresented: $showingDeleteError) {
            Button(String(localized: "button.ok"), role: .cancel) {}
        } message: {
            Text(deleteErrorMessage)
        }
        .alert(String(localized: "error.generic.title", defaultValue: "Error"), isPresented: $showingResumeError) {
            Button(String(localized: "button.ok"), role: .cancel) {}
        } message: {
            Text(resumeErrorMessage)
        }
        .sheet(isPresented: $showingEditModal) {
            if let viewModel = viewModel,
               let catVM = categoriesViewModel,
               let accVM = accountsViewModel,
               let balanceCoordinator = balanceCoordinator {
                TransactionEditView(
                    transaction: transaction,
                    transactionsViewModel: viewModel,
                    categoriesViewModel: catVM,
                    accountsViewModel: accVM,
                    transactionStore: transactionStore,
                    accounts: accVM.accountsForTransactionEdit(tx: transaction),
                    customCategories: catVM.customCategories,
                    balanceCoordinator: balanceCoordinator
                )
                // A plain sheet, not a zoom from the row's icon: a zoomed screen shrinks and
                // follows the finger on any small drag, so the form rocked under taps on its
                // categories and keypad (App Store review, 19 Dec 2026).
            }
        }
    }

    private func resumeRecurringSeries() async {
        do {
            guard let seriesId = transaction.recurringSeriesId else { return }

            let subcategoryIds = categoriesViewModel?
                .getSubcategoriesForTransaction(transaction.id)
                .map { $0.id } ?? []

            let idsBefore = Set(transactionStore.transactions.map { $0.id })

            try await transactionStore.resumeSeries(id: seriesId)

            if !subcategoryIds.isEmpty, let catVM = categoriesViewModel {
                let idsAfter = Set(transactionStore.transactions.map { $0.id })
                let newIds = idsAfter.subtracting(idsBefore)
                for id in newIds {
                    catVM.linkSubcategoriesToTransaction(
                        transactionId: id,
                        subcategoryIds: subcategoryIds
                    )
                }
            }

            HapticManager.success()
        } catch {
            await MainActor.run {
                resumeErrorMessage = error.localizedDescription
                showingResumeError = true
                HapticManager.error()
            }
        }
    }
}


// MARK: - Previews

#Preview("Expense") {
    let coordinator = AppCoordinator()
    let kaspi = Account(id: "acc-kaspi", name: "Kaspi Gold", currency: "KZT",
                        iconSource: .brandService("kaspi.kz"), initialBalance: 150_000)
    let tx = Transaction(
        id: "preview-expense",
        date: DateFormatters.dateFormatter.string(from: Date()),
        description: "Кофе и перекус",
        amount: 2_500,
        currency: "KZT",
        type: .expense,
        category: "Food",
        accountId: "acc-kaspi"
    )
    let style = CategoryStyleHelper.cached(category: tx.category, type: tx.type, customCategories: [])

    List {
        TransactionCard(
            transaction: tx,
            currency: "KZT",
            styleData: style,
            sourceAccount: kaspi,
            viewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            balanceCoordinator: coordinator.accountsViewModel.balanceCoordinator
        )
    }
    .listStyle(.plain)
    .environment(coordinator.transactionStore)
}

#Preview("Transfer") {
    let coordinator = AppCoordinator()
    let src = Account(id: "acc-src", name: "Kaspi Gold", currency: "KZT",
                      iconSource: .brandService("kaspi.kz"), initialBalance: 150_000)
    let tgt = Account(id: "acc-tgt", name: "Halyk Bank", currency: "KZT",
                      iconSource: .brandService("halykbank.kz"), initialBalance: 250_000)
    let tx = Transaction(
        id: "preview-transfer",
        date: DateFormatters.dateFormatter.string(from: Date()),
        description: "Перевод",
        amount: 50_000,
        currency: "KZT",
        type: .internalTransfer,
        category: "Transfer",
        accountId: "acc-src",
        targetAccountId: "acc-tgt"
    )
    let style = CategoryStyleHelper.cached(category: tx.category, type: tx.type, customCategories: [])

    List {
        TransactionCard(
            transaction: tx,
            currency: "KZT",
            styleData: style,
            sourceAccount: src,
            targetAccount: tgt,
            viewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            balanceCoordinator: coordinator.accountsViewModel.balanceCoordinator
        )
    }
    .listStyle(.plain)
    .environment(coordinator.transactionStore)
}
