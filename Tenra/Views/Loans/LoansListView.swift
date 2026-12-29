//
//  LoansListView.swift
//  Tenra
//
//  List view displaying all loans and installments with progress,
//  next payment info, and navigation to detail/edit views.
//

import OSLog
import SwiftUI

struct LoansListView: View {
    let loansViewModel: LoansViewModel
    let transactionsViewModel: TransactionsViewModel
    let balanceCoordinator: BalanceCoordinator
    /// Set when Ten's "create" button opened this list (AssistantRoute.create): the form for a
    /// new one opens once, through the list's own add path and its Pro gate, with these fields.
    var adding: AgentFormPrefill? = nil
    @State private var startedAdding = false
    @Environment(AppCoordinator.self) private var appCoordinator
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(PremiumManager.self) private var premium

    @State private var showingAddLoan = false
    @State private var showingPaywall = false
    @State private var showingPayAll = false
    @State private var selectedFilter: LoanFilter = .all
    @State private var payAllError: String? = nil
    @State private var isClosedSectionExpanded = false
    /// "Today" for this month's payment statuses. Refreshed on a significant time change,
    /// which fires at midnight and, when midnight passed in the background, on return to the
    /// foreground: a new month must not keep last month's statuses.
    @State private var today = Date()
    // DesignKit 8.0.0's list actions: select several, reorder, edit and delete from the menu.
    @State private var mode: CardListMode = .browsing
    @State private var selection: Set<String> = []
    @State private var editingLoan: Account?
    /// The loans a confirmation is asked for: one from its menu, or the ones selected.
    @State private var loansToDelete: [Account] = []

    private let logger = Logger(subsystem: "Tenra", category: "LoansListView")

    enum LoanFilter: String, CaseIterable {
        case all
        case credits
        case installments

        var label: String {
            switch self {
            case .all: return String(localized: "loan.filterAll", defaultValue: "All")
            case .credits: return String(localized: "loan.filterCredits", defaultValue: "Credits")
            case .installments: return String(localized: "loan.filterInstallments", defaultValue: "Installments")
            }
        }
    }

    /// Только активные кредиты — закрытые живут в отдельной секции ниже и не
    /// участвуют в фильтре.
    private var filteredLoans: [Account] {
        applyTypeFilter(to: loansViewModel.activeLoans)
    }

    private var filteredClosedLoans: [Account] {
        applyTypeFilter(to: loansViewModel.closedLoans)
    }

    private func applyTypeFilter(to loans: [Account]) -> [Account] {
        switch selectedFilter {
        case .all: return loans
        case .credits: return loans.filter { $0.loanInfo?.loanType == .annuity }
        case .installments: return loans.filter { $0.loanInfo?.loanType == .installment }
        }
    }

    /// The free plan holds one loan still being paid (`FreeLimit`); past it every add path goes
    /// to the paywall.
    private func addLoan() {
        HapticManager.light()
        if FreeLimit.loans.allowsAnother(kept: loansViewModel.activeLoans.count, isPro: premium.isPro) {
            showingAddLoan = true
        } else {
            showingPaywall = true
        }
    }

    /// A drag in DesignKit's `CardList`: the active loans' own order (`Account.order`), only
    /// while every loan is shown (a filtered list has gaps the move can't place).
    private func moveLoan(from source: IndexSet, to destination: Int) {
        var reordered = filteredLoans
        reordered.move(fromOffsets: source, toOffset: destination)
        transactionStore.reorderAccounts(reordered.map(\.id))
    }

    private func confirmDelete(_ loans: [Account]) {
        HapticManager.warning()
        loansToDelete = loans
    }

    var body: some View {
        Group {
            if loansViewModel.loans.isEmpty {
                MascotEmptyState(
                    icon: "creditcard",
                    title: String(localized: "loan.emptyTitle", defaultValue: "No Loans"),
                    description: String(localized: "loan.emptyDescription", defaultValue: "Add your credits and installments to track payments and progress"),
                    actionTitle: String(localized: "loan.newTitle"),
                    action: addLoan,
                    line: String(localized: "assistant.empty.loans")
                )
            } else {
                let monthStatuses = currentMonthStatuses
                ScrollView {
                    VStack(spacing: AppSpacing.md) {
                        // Summary card
                        loansSummary(monthStatuses: monthStatuses)
                            .chartAppear()
                            .screenPadding()

                        // Filter
                        if hasMultipleTypes {
                            SegmentedPicker(
                                title: String(localized: "loan.filter", defaultValue: "Filter"),
                                selection: $selectedFilter,
                                options: LoanFilter.allCases.map { (label: $0.label, value: $0) }
                            )
                            .screenPadding()
                        }

                        // Loan cards: DesignKit's `CardList` of ready-made cards (8.0.0): a tap opens
                        // a loan, a long press shows Edit and Delete, the toolbar selects and
                        // reorders.
                        CardList(
                            filteredLoans,
                            layout: .stack,
                            mode: mode,
                            selection: $selection,
                            onMove: selectedFilter == .all ? moveLoan : nil
                        ) { loan in
                            NavigationLink(value: FinancesDestination.loanDetail(loan.id)) {
                                LoanCard(loan: loan, monthStatus: monthStatuses[loan.id])
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("loans.card")
                            .contextMenu { loanMenu(loan) }
                        }
                        .screenPadding()

                        if mode == .browsing {
                            FreeLimitRow(.loans, kept: loansViewModel.activeLoans.count, action: addLoan)
                                .screenPadding()
                        }

                        if !filteredClosedLoans.isEmpty {
                            closedLoansSection
                        }
                    }
                    .padding(.vertical, AppSpacing.md)
                }
            }
        }
        .navigationTitle(String(localized: "loan.listTitle", defaultValue: "Loans"))
        .cardListToolbar(
            mode: $mode,
            selection: $selection,
            allIDs: filteredLoans.map(\.id),
            canReorder: selectedFilter == .all,
            addLabel: String(localized: "loan.newTitle"),
            onAdd: addLoan,
            onDeleteSelected: {
                confirmDelete(filteredLoans.filter { selection.contains($0.id) })
            }
        )
        .sheet(item: $editingLoan) { loan in
            LoanEditView(
                loansViewModel: loansViewModel,
                account: loan,
                onSave: { updatedAccount in
                    loansViewModel.updateLoan(updatedAccount)
                    transactionsViewModel.recalculateAccountBalances()
                    editingLoan = nil
                }
            )
        }
        // As on the loan's own screen: retiring a loan keeps its payments (real expenses),
        // one entered by mistake goes with them.
        .alert(
            loansToDelete.count > 1
                ? String(format: String(localized: "bulk.deleteLoans.title"), loansToDelete.count)
                : String(localized: "loan.deleteTitle"),
            isPresented: Binding(get: { !loansToDelete.isEmpty }, set: { if !$0 { loansToDelete = [] } })
        ) {
            Button(String(localized: "button.cancel"), role: .cancel) {}
            Button(
                loansToDelete.count > 1
                    ? String(localized: "bulk.deleteLoans.onlyLoans")
                    : String(localized: "loan.deleteKeepPayments"),
                role: .destructive
            ) {
                deleteLoans(keepingPayments: true)
            }
            Button(
                loansToDelete.count > 1
                    ? String(localized: "bulk.deleteLoans.withPayments")
                    : String(localized: "loan.deleteWithPayments"),
                role: .destructive
            ) {
                deleteLoans(keepingPayments: false)
            }
        } message: {
            Text(String(localized: "loan.deleteMessage", defaultValue: "Payments made on this loan are real expenses on your bank accounts. You can keep them in history, or delete them along with the loan."))
        }
        .task {
            // Ten's button: straight into the form, once.
            guard adding != nil, !startedAdding else { return }
            startedAdding = true
            // After the push that brought this list, or the sheet is dropped.
            try? await Task.sleep(for: .milliseconds(450))
            addLoan()
        }
        .paywallSheet(isPresented: $showingPaywall, source: .loanAdd, onUnlocked: {
            // After unlocking Pro, continue straight into the add-loan flow.
            showingAddLoan = true
        })
        .sheet(isPresented: $showingAddLoan) {
            LoanEditView(
                loansViewModel: loansViewModel,
                account: nil,
                onSave: { newAccount in
                    loansViewModel.addLoanAccount(newAccount)
                    showingAddLoan = false
                },
                prefill: adding
            )
        }
        .sheet(isPresented: $showingPayAll) {
            LoanPayAllView(
                activeLoans: activeLoans,
                availableAccounts: loansViewModel.accountsViewModel.regularAccounts,
                currency: loansViewModel.loans.first?.currency ?? "KZT",
                defaultAmounts: lastPaidAmounts(for: activeLoans),
                onPayAll: { amounts, sourceAccountId, dateStr in
                    payAllLoans(amounts: amounts, sourceAccountId: sourceAccountId, dateStr: dateStr)
                }
            )
        }
        .overlay(alignment: .top) {
            if let msg = payAllError {
                MessageBanner.error(msg)
                    .padding(.horizontal, AppSpacing.md)
                    .padding(.top, AppSpacing.sm)
                    .transition(.popIn)
                    .zIndex(1)
            }
        }
        .animation(AppAnimation.gentleSpring, value: payAllError)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            today = Date()
        }
    }

    // MARK: - Actions

    @ViewBuilder
    private func loanMenu(_ loan: Account) -> some View {
        Button {
            editingLoan = loan
        } label: {
            Label(String(localized: "button.edit"), symbol: "pencil")
        }
        Button(role: .destructive) {
            confirmDelete([loan])
        } label: {
            Label(String(localized: "button.delete"), symbol: "trash")
        }
    }

    private func deleteLoans(keepingPayments: Bool) {
        HapticManager.warning()
        let doomed = loansToDelete
        loansToDelete = []
        Task {
            for loan in doomed {
                if keepingPayments {
                    await loansViewModel.deleteLoanPreservingPayments(loan, transactionStore: transactionStore)
                } else {
                    await transactionStore.deleteTransactions(forAccountId: loan.id)
                    loansViewModel.deleteLoan(loan)
                }
            }
            transactionsViewModel.recalculateAccountBalances()
        }
        withAnimation(AppAnimation.contentSpring) {
            selection.removeAll()
            mode = .browsing
        }
    }

    // MARK: - Month status

    /// This month's payment status of each active loan, by loan id (no entry: nothing due this
    /// month). Computed in `body`, not cached, so it can't go stale: reading `transactions`
    /// subscribes the screen to every add, edit and delete (`mutationVersion` itself is
    /// @ObservationIgnored), `currencyRatesVersion` to the rates a payment in another
    /// currency converts at, the loans' own state comes through `activeLoans`, and `today`
    /// turns over with the day. A handful of loans, each with its own small bucket.
    private var currentMonthStatuses: [String: LoanMonthStatus] {
        _ = transactionStore.transactions.count
        _ = transactionStore.currencyRatesVersion
        let transactionsByAccount = transactionStore.transactionsByAccount
        let accountsById = transactionStore.accountById
        let rates = RateSnapshot()
        var statuses: [String: LoanMonthStatus] = [:]
        for loan in loansViewModel.activeLoans {
            statuses[loan.id] = LoanMonthStatusService.status(
                loan: loan,
                loanTransactions: transactionsByAccount[loan.id] ?? [],
                today: today,
                rates: rates,
                accountsById: accountsById
            )
        }
        return statuses
    }

    // MARK: - Closed loans

    /// Погашенные кредиты держим отдельно и свёрнутыми: они не требуют действий, но
    /// историю платежей и график по ним пользователь должен уметь открыть.
    ///
    /// DesignKit's `ExpandableSection` (8.25.0): it opens without clipping, so the glass cards
    /// keep their glow (the system `DisclosureGroup` clipped it). The title keeps this screen's
    /// h4 with the count after it.
    private var closedLoansSection: some View {
        ExpandableSection(isExpanded: $isClosedSectionExpanded) {
            HStack(spacing: AppSpacing.md) {
                Text(String(localized: "loan.closedSection", defaultValue: "Closed"))
                    .font(AppTypography.h4)
                    .foregroundStyle(AppColors.Text.primary)
                Text("\(filteredClosedLoans.count)")
                    .font(AppTypography.h4)
                    .foregroundStyle(AppColors.Text.secondary)
            }
        } content: {
            ForEach(filteredClosedLoans) { loan in
                NavigationLink(value: FinancesDestination.loanDetail(loan.id)) {
                    LoanCard(loan: loan)
                }
                .buttonStyle(.plain)
                .contextMenu { loanMenu(loan) }
            }
        }
        .screenPadding()
        .padding(.top, AppSpacing.md)
    }

    // MARK: - Summary

    private func loansSummary(monthStatuses: [String: LoanMonthStatus]) -> some View {
        // Закрытые кредиты исключены из всех сводных чисел: их остаток равен нулю, а
        // monthlyPayment остаётся заполненным навсегда и раздувал бы «Ежемесячно».
        let active = loansViewModel.activeLoans
        let baseCurrency = transactionsViewModel.appSettings.baseCurrency
        // Reading `currencyRatesVersion` re-renders the totals below once FX rates land.
        _ = transactionStore.currencyRatesVersion
        let rates = RateSnapshot()

        // Loans in several currencies are summed in the base currency (they were summed
        // raw, labelled with the first loan's currency); one currency stays as it is.
        let totals = LoanMonthStatusService.summaryTotals(loans: active, baseCurrency: baseCurrency, rates: rates)
        let summaryCurrency = totals.currency ?? loansViewModel.loans.first?.currency ?? "KZT"

        // What is still to pay this month (each unpaid loan's amount due minus this month's
        // payments), in the base currency. Hidden when no active loan has a payment due.
        let unpaidThisMonth: Double? = monthStatuses.isEmpty ? nil : LoanMonthStatusService.unpaidTotal(
            loans: active,
            statuses: monthStatuses,
            baseCurrency: baseCurrency,
            rates: rates
        )

        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(String(localized: "loan.totalDebt", defaultValue: "Total Debt"))
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                    FormattedAmountText(
                        amount: totals.debt,
                        currency: summaryCurrency,
                        fontSize: AppTypography.h3
                    )
                }
                Spacer()
                VStack(alignment: .trailing, spacing: AppSpacing.xs) {
                    Text(String(localized: "loan.monthlyTotal", defaultValue: "Monthly"))
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                    FormattedAmountText(
                        amount: totals.monthly,
                        currency: summaryCurrency,
                        fontSize: AppTypography.h3,
                        color: AppColors.Text.primary
                    )
                }
            }

            if let unpaidThisMonth {
                HStack {
                    Text(String(localized: "loan.unpaidThisMonth", defaultValue: "Unpaid this month"))
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                    Spacer()
                    FormattedAmountText(
                        amount: unpaidThisMonth,
                        currency: baseCurrency,
                        fontSize: AppTypography.bodyEmphasis,
                        color: unpaidThisMonth > 0 ? AppColors.Status.warning : Color.income
                    )
                }
            }

            Text(String(format: NSLocalizedString("loan.activeCount", comment: "Count with plural forms in Localizable.stringsdict"), active.count))
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
        }
        .padding(AppSpacing.lg)
        .cardStyle()
    }

    private var hasMultipleTypes: Bool {
        let types = Set(loansViewModel.loans.compactMap { $0.loanInfo?.loanType })
        return types.count > 1
    }

    private var activeLoans: [Account] {
        loansViewModel.activeLoans
    }

    /// Pay All only available when all active loans share a single currency
    private var canPayAll: Bool {
        let currencies = Set(activeLoans.map(\.currency))
        return currencies.count == 1
    }

    /// Resolves a per-loan default payment amount = the most recent linked
    /// loan-payment for that loan, falling back to `monthlyPayment` when no
    /// prior payment exists.
    private func lastPaidAmounts(for loans: [Account]) -> [String: Decimal] {
        var result: [String: Decimal] = [:]
        let allPayments = transactionStore.transactions.filter {
            $0.type == .loanPayment || $0.type == .loanEarlyRepayment
        }
        for loan in loans {
            let mostRecent = allPayments
                .filter { $0.targetAccountId == loan.id || $0.accountId == loan.id }
                .sorted { $0.date > $1.date }
                .first
            if let mostRecent {
                result[loan.id] = Decimal(mostRecent.amount)
            }
        }
        return result
    }

    private func payAllLoans(amounts: [String: Decimal], sourceAccountId: String, dateStr: String) {
        Task {
            var failedLoanNames: [String] = []
            for loan in activeLoans {
                guard let loanInfo = loan.loanInfo else { continue }
                let amount = amounts[loan.id] ?? loanInfo.monthlyPayment
                if let transaction = loansViewModel.makeManualPayment(
                    accountId: loan.id,
                    amount: amount,
                    date: dateStr,
                    sourceAccountId: sourceAccountId
                ) {
                    do {
                        _ = try await transactionStore.add(transaction)
                    } catch {
                        logger.error("Failed to add payment for \(loan.name): \(error.localizedDescription)")
                        failedLoanNames.append(loan.name)
                    }
                } else {
                    // e.g. no rate to convert the payment into the paying card's currency
                    failedLoanNames.append(loan.name)
                }
            }
            transactionsViewModel.recalculateAccountBalances()
            if !failedLoanNames.isEmpty {
                payAllError = String(localized: "loan.payAllPartialFailed \(failedLoanNames.joined(separator: ", "))")
                try? await Task.sleep(for: .seconds(4))
                payAllError = nil
            }
        }
    }
}

// MARK: - Previews

#Preview("Loans List") {
    let coordinator = AppCoordinator()
    let sampleLoans: [Account] = [
        Account(
            id: "preview-loan-1",
            name: "Car Loan",
            currency: "KZT",
            iconSource: .brandService("halykbank.kz"),
            loanInfo: LoanInfo(
                bankName: "Halyk Bank",
                loanType: .annuity,
                originalPrincipal: 5_000_000,
                remainingPrincipal: 3_500_000,
                interestRateAnnual: 18.5,
                termMonths: 36,
                startDate: "2025-06-01",
                paymentDay: 15,
                paymentsMade: 9
            ),
            initialBalance: 3_500_000
        ),
        Account(
            id: "preview-loan-2",
            name: "iPhone Installment",
            currency: "KZT",
            iconSource: .brandService("kaspi.kz"),
            loanInfo: LoanInfo(
                bankName: "Kaspi Bank",
                loanType: .installment,
                originalPrincipal: 600_000,
                remainingPrincipal: 400_000,
                interestRateAnnual: 0,
                termMonths: 12,
                startDate: "2026-01-15",
                paymentDay: 15,
                paymentsMade: 2
            ),
            initialBalance: 400_000
        )
    ]
    let _ = sampleLoans.forEach { coordinator.transactionStore.addAccount($0) }

    NavigationStack {
        LoansListView(
            loansViewModel: coordinator.loansViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            balanceCoordinator: coordinator.balanceCoordinator
        )
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        // Required: the view reads `@Environment(PremiumManager.self)` for the Pro gate.
        // A non-optional `@Environment(T.self)` traps during dynamic-property update when
        // T isn't in the environment, so omitting it crashes the preview process.
        .environment(PremiumManager.shared)
    }
}

#Preview("Loans List - Empty") {
    let coordinator = AppCoordinator()

    NavigationStack {
        LoansListView(
            loansViewModel: coordinator.loansViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            balanceCoordinator: coordinator.balanceCoordinator
        )
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        // Required: the view reads `@Environment(PremiumManager.self)` for the Pro gate.
        // A non-optional `@Environment(T.self)` traps during dynamic-property update when
        // T isn't in the environment, so omitting it crashes the preview process.
        .environment(PremiumManager.shared)
    }
}
