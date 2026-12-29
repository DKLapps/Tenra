//
//  LoanDetailView.swift
//  Tenra
//
//  Detail view for loan/installment accounts. Uses EntityDetailScaffold for
//  hero/actions/history composition. Payment breakdown, stats, and the
//  amortization schedule live in the scaffold's `customSections` slot.
//

import OSLog
import SwiftUI

struct LoanDetailView: View {
    let loansViewModel: LoansViewModel
    let transactionsViewModel: TransactionsViewModel
    let balanceCoordinator: BalanceCoordinator
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(AppCoordinator.self) private var appCoordinator
    let accountId: String
    /// Set when Ten's "loan_payment" button opened this screen (AssistantRoute.loanPayment):
    /// the payment form opens once, as "Make Payment" opens it.
    var paying = false
    @State private var startedPaying = false

    @State private var showingEditView = false
    @State private var showingPayment = false
    @State private var showingEarlyRepayment = false
    @State private var showingRateChange = false
    @State private var showingDeleteConfirmation = false
    @State private var showingLinkPayments = false
    @State private var showFullSchedule = false
    /// A new asset bought with this loan (plan-assets-roadmap 1.2); Tenra Pro first past the free limit.
    @State private var showingAssetForm = false
    @State private var showingAssetPaywall = false
    @State private var cachedSchedule: [LoanPaymentService.AmortizationEntry] = []
    @State private var cachedTransactions: [Transaction] = []
    @State private var paymentError: String? = nil
    @State private var payoffMessage: String? = nil
    /// Counts payoffs seen on this screen: each one bursts confetti (DesignKit's celebration).
    @State private var payoffCelebrations = 0
    /// "Today" for this month's payment status; refreshed on a significant time change
    /// (midnight, or back in the foreground after midnight passed), like `LoansListView`.
    @State private var today = Date()
    @Environment(\.dismiss) private var dismiss
    @Environment(TimeFilterManager.self) private var timeFilterManager

    private let logger = Logger(subsystem: "Tenra", category: "LoanDetailView")

    /// Live lookup — reflects rename / rate change / payment updates without re-navigation.
    private var liveAccount: Account? {
        loansViewModel.getLoan(by: accountId)
    }

    /// Refresh key bumps on ANY transaction mutation (add/update/delete), not just
    /// count changes — so editing a linked payment's amount refreshes the cached
    /// list immediately instead of waiting for re-navigation.
    private struct RefreshKey: Equatable {
        let mutationVersion: Int
        let accountId: String
    }

    private var refreshTrigger: RefreshKey {
        // Touch the observable transactions array so the body re-evaluates on any
        // tx mutation (mutationVersion is @ObservationIgnored on its own).
        _ = transactionStore.transactions.count
        return RefreshKey(
            mutationVersion: transactionStore.mutationVersion,
            accountId: accountId
        )
    }

    private func refreshTransactions() async {
        cachedTransactions = transactionStore.transactions
            .filter { $0.accountId == accountId || $0.targetAccountId == accountId }
            .sorted { $0.date > $1.date }
    }

    /// Drives amortization-schedule regeneration: bumps whenever any loan field
    /// that affects the schedule (or its paid markers) changes — so marking a
    /// payment paid re-renders the rows without re-navigation.
    private var scheduleKey: String {
        guard let li = liveAccount?.loanInfo else { return accountId }
        return "\(accountId)|\(li.paymentsMade)|\(li.remainingPrincipal)|\(li.termMonths)|\(li.monthlyPayment)|\(li.interestRateAnnual)|\(li.earlyRepayments.count)"
    }

    /// Most recent loan-payment for this loan — feeds the LoanPaymentView defaults
    /// (amount + previously-used category). Real-world payments are usually rounded
    /// above the calculated annuity (e.g. 340 000 vs 336 829), so the prior actual
    /// is the best suggestion.
    ///
    /// Derived from cachedTransactions (already account-filtered and sorted
    /// date-descending by refreshTransactions) — NOT from the full 19k store array.
    /// cachedTransactions has the same account predicate (accountId/targetAccountId)
    /// and is already sorted date-descending, so first(where:) returns the same
    /// element the old filter→sorted→first chain did.
    private var mostRecentPayment: Transaction? {
        cachedTransactions.first {
            $0.type == .loanPayment || $0.type == .loanEarlyRepayment
        }
    }

    private var lastPaidAmount: Decimal? {
        mostRecentPayment.map { Decimal($0.amount) }
    }

    /// Previously-used expense category for this loan (skips the technical
    /// "Loan Payment" sentinel so the UI doesn't pre-select a non-list value).
    private var lastUsedCategory: String? {
        guard let category = mostRecentPayment?.category,
              !category.isEmpty,
              category != TransactionType.loanPaymentCategoryName else {
            return nil
        }
        return category
    }

    /// Previously-used subcategory ids for this loan's most recent payment —
    /// resolved through `categoriesViewModel` since they're stored as a M:N
    /// relationship rather than directly on the transaction.
    private var lastUsedSubcategoryIds: Set<String> {
        guard let txId = mostRecentPayment?.id else { return [] }
        return Set(appCoordinator.categoriesViewModel
            .getSubcategoriesForTransaction(txId)
            .map(\.id))
    }

    /// Initial category for a new payment form — prefers the most recent
    /// payment's category (mirrors user habits), falls back to the loan's
    /// configured `defaultCategory`. Returns `nil` when neither applies so the
    /// picker stays unselected.
    private func resolvedInitialCategory(for loanInfo: LoanInfo) -> String? {
        if let lastUsed = lastUsedCategory { return lastUsed }
        guard let stored = loanInfo.defaultCategory,
              !stored.isEmpty,
              stored != TransactionType.loanPaymentCategoryName,
              expensePickerCategories.contains(stored) else { return nil }
        return stored
    }

    /// Initial subcategories for a new payment form — last-used wins when there
    /// were prior payments; otherwise we fall back to the loan's configured
    /// defaults so users don't repeatedly tag every payment.
    private func resolvedInitialSubcategoryIds(for loanInfo: LoanInfo) -> Set<String> {
        if mostRecentPayment != nil {
            return lastUsedSubcategoryIds
        }
        return Set(loanInfo.defaultSubcategoryIds)
    }

    /// Smart default source account for new payments — uses the same ranking the
    /// add-transaction flow uses (recency + volume) instead of naively picking the
    /// first account. Falls back to the first regular account when no suggestion
    /// qualifies (or the suggestion is itself a loan/deposit container).
    private var suggestedSourceAccountId: String? {
        let suggested = loansViewModel.accountsViewModel.suggestedAccount(
            forCategory: "",
            transactions: transactionsViewModel.allTransactions
        )
        if let suggested, !suggested.isLoan, !suggested.isDeposit {
            return suggested.id
        }
        return loansViewModel.accountsViewModel.regularAccounts.first?.id
    }

    /// Expense-catalog categories shown in the LoanPaymentView picker.
    ///
    /// Restricted to **currently active** custom categories — we deliberately
    /// don't backfill from `transactionStore.transactions.category` (the way the
    /// edit flow does) because deleted categories that still appear on legacy
    /// transactions shouldn't be offered as options for a brand-new payment.
    private var expensePickerCategories: [String] {
        let names = appCoordinator.categoriesViewModel.customCategories
            .filter { $0.type == .expense }
            .map(\.name)
        return names.sortedByCustomOrder(
            customCategories: appCoordinator.categoriesViewModel.customCategories,
            type: .expense
        )
    }

    var body: some View {
        Group {
            if let account = liveAccount {
                scaffold(for: account)
            } else {
                EmptyState(
                    icon: "creditcard",
                    title: String(localized: "loan.notFound", defaultValue: "Loan not found"),
                    description: String(localized: "emptyState.tryDifferentSearch")
                )
                .navigationTitle(String(localized: "loan.title", defaultValue: "Loan"))
            }
        }
        .overlay(alignment: .top) {
            if let msg = paymentError {
                MessageBanner.error(msg)
                    .padding(.horizontal, AppSpacing.md)
                    .padding(.top, AppSpacing.sm)
                    .transition(.popIn)
                    .zIndex(1)
            } else if let msg = payoffMessage {
                MessageBanner.success(msg)
                    .padding(.horizontal, AppSpacing.md)
                    .padding(.top, AppSpacing.sm)
                    .transition(.popIn)
                    .zIndex(1)
            }
        }
        .animation(AppAnimation.gentleSpring, value: paymentError)
        .animation(AppAnimation.gentleSpring, value: payoffMessage)
        // The haptic is the payoff handler's own (below).
        .celebration(trigger: payoffCelebrations, playsHaptic: false)
        // Fires only on the false → true edge, so re-opening an already-closed loan
        // stays quiet — the banner marks the moment the debt was cleared, not the state.
        .onChange(of: liveAccount?.isPaidOffLoan) { wasPaidOff, isPaidOff in
            guard wasPaidOff == false, isPaidOff == true else { return }
            // Ten's moment over the app, or the confetti and its haptic where Ten is not.
            if let account = liveAccount,
               TenMoments.shared.celebrate(.loanPaidOff(name: account.name), key: "loan:\(account.id)") {
                // The moment's own haptic.
            } else {
                HapticManager.success()
                payoffCelebrations += 1
            }
            payoffMessage = String(
                localized: "loan.payoffCelebration",
                defaultValue: "Loan paid off. Nice work."
            )
            Task {
                try? await Task.sleep(for: .seconds(5))
                payoffMessage = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            today = Date()
        }
        .usageFeature(.loan)
    }

    /// The accounts on the other leg of the loan's transactions (the banks its payments came
    /// from). Read before a delete: only their balances change, so they are recalculated
    /// instead of every account.
    private func counterpartAccountIds(of loanId: String) -> Set<String> {
        var ids = Set<String>()
        for tx in transactionStore.transactionsByAccount[loanId] ?? [] {
            if let id = tx.accountId { ids.insert(id) }
            if let id = tx.targetAccountId { ids.insert(id) }
        }
        ids.remove(loanId)
        return ids
    }

    private func showPaymentError(_ message: String) {
        paymentError = message
        Task {
            try? await Task.sleep(for: .seconds(4))
            paymentError = nil
        }
    }

    @ViewBuilder
    private func scaffold(for account: Account) -> some View {
        let accountsById = Dictionary(
            uniqueKeysWithValues: transactionsViewModel.accounts.map { ($0.id, $0) }
        )
        let monthStatus = currentMonthStatus(for: account)

        EntityDetailScaffold(
            navigationTitle: account.name,
            navigationAmount: account.loanInfo.map {
                NSDecimalNumber(decimal: $0.remainingPrincipal).doubleValue
            },
            navigationCurrency: account.currency,
            // A closed loan takes no more money: offering "Make Payment" on a zero
            // balance would drive `remainingPrincipal` negative and silently reopen it.
            primaryAction: account.isPaidOffLoan ? nil : ActionConfig(
                title: String(localized: "loan.makePayment", defaultValue: "Make Payment"),
                systemImage: "banknote",
                action: {
                    HapticManager.light()
                    showingPayment = true
                }
            ),
            secondaryAction: account.isPaidOffLoan ? nil : ActionConfig(
                title: String(localized: "loan.earlyRepayment", defaultValue: "Early Repayment"),
                systemImage: "bolt.fill",
                action: {
                    HapticManager.light()
                    showingEarlyRepayment = true
                }
            ),
            infoRows: [],
            transactions: cachedTransactions,
            historyCurrency: account.currency,
            accountsById: accountsById,
            styleHelper: { tx in
                CategoryStyleHelper.cached(
                    category: tx.category,
                    type: tx.type,
                    customCategories: appCoordinator.categoriesViewModel.customCategories
                )
            },
            viewModel: transactionsViewModel,
            categoriesViewModel: appCoordinator.categoriesViewModel,
            accountsViewModel: loansViewModel.accountsViewModel,
            balanceCoordinator: balanceCoordinator,
            hero: {
                HeroSection(
                    icon: account.iconSource,
                    title: account.name,
                    primaryAmount: account.loanInfo.map {
                        NSDecimalNumber(decimal: $0.remainingPrincipal).doubleValue
                    } ?? 0,
                    primaryCurrency: account.currency,
                    subtitle: heroSubtitle(for: account, monthStatus: monthStatus),
                    progress: progressConfig(for: account),
                    showBaseConversion: true,
                    baseCurrency: transactionsViewModel.appSettings.baseCurrency
                ) {
                    if let monthStatus {
                        LoanMonthStatusBadge(status: monthStatus)
                    }
                }
            },
            customSections: {
                loanCustomSections(for: account)
            },
            toolbarMenu: {
                loanToolbarMenu
            }
        )
        .heroAccentGlow(icon: account.iconSource)
        .sheet(isPresented: $showingAssetForm) {
            let store = appCoordinator.transactionStore
            AssetEditView(
                asset: nil,
                loanAccounts: store.accounts.filter { $0.loanInfo != nil },
                baseCurrency: transactionsViewModel.appSettings.baseCurrency,
                linkOptions: AssetLinkOptions.make(store: store, assets: appCoordinator.assetStore, excluding: nil),
                initialLoanAccountId: account.id
            ) { asset in
                Task { await appCoordinator.assetStore.add(asset) }
            }
        }
        // After unlocking Pro, the form opens.
        .paywallSheet(isPresented: $showingAssetPaywall, source: .assetAdd, onUnlocked: {
            showingAssetForm = true
        })
        .sheet(isPresented: $showingEditView) {
            LoanEditView(
                loansViewModel: loansViewModel,
                account: account,
                onSave: { updatedAccount in
                    loansViewModel.updateLoan(updatedAccount)
                    transactionsViewModel.recalculateBalances(for: [updatedAccount.id])
                    showingEditView = false
                }
            )
        }
        .task {
            // Ten's button: straight into the payment form, once. A closed loan takes no more.
            guard paying, !startedPaying, !account.isPaidOffLoan else { return }
            startedPaying = true
            // After the push that brought this screen, or the sheet is dropped.
            try? await Task.sleep(for: .milliseconds(450))
            showingPayment = true
        }
        .sheet(isPresented: $showingPayment) {
            if let loanInfo = account.loanInfo {
                LoanPaymentView(
                    account: account,
                    loanInfo: loanInfo,
                    availableAccounts: loansViewModel.accountsViewModel.regularAccounts,
                    balanceCoordinator: balanceCoordinator,
                    baseCurrency: transactionsViewModel.appSettings.baseCurrency,
                    appSettings: transactionsViewModel.appSettings,
                    lastPaidAmount: lastPaidAmount,
                    availableCategories: expensePickerCategories,
                    customCategories: appCoordinator.categoriesViewModel.customCategories,
                    categoriesViewModel: appCoordinator.categoriesViewModel,
                    initialCategory: resolvedInitialCategory(for: loanInfo),
                    initialSubcategoryIds: resolvedInitialSubcategoryIds(for: loanInfo),
                    defaultSourceAccountId: suggestedSourceAccountId,
                    onPayment: { result in
                        if let transaction = loansViewModel.makeManualPayment(
                            accountId: account.id,
                            amount: result.amount,
                            date: result.date,
                            sourceAccountId: result.sourceAccountId,
                            description: result.note,
                            category: result.category
                        ) {
                            Task {
                                do {
                                    _ = try await transactionStore.add(transaction)
                                    linkSubcategories(result.subcategoryIds, to: transaction)
                                    // Only the source bank + the loan account change —
                                    // a targeted recalc avoids the multi-second stall of
                                    // rescanning all transactions across every account.
                                    transactionsViewModel.recalculateBalances(
                                        for: [result.sourceAccountId, account.id]
                                    )
                                } catch {
                                    logger.error("Failed to add loan payment: \(error.localizedDescription)")
                                    showPaymentError(String(localized: "loan.paymentFailed", defaultValue: "Payment failed. Please try again."))
                                }
                            }
                        } else {
                            // e.g. no rate to convert the payment into the paying card's currency
                            showPaymentError(String(localized: "loan.paymentFailed", defaultValue: "Payment failed. Please try again."))
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingEarlyRepayment) {
            if let loanInfo = account.loanInfo {
                LoanEarlyRepaymentView(
                    account: account,
                    loanInfo: loanInfo,
                    availableAccounts: loansViewModel.accountsViewModel.regularAccounts,
                    balanceCoordinator: balanceCoordinator,
                    baseCurrency: transactionsViewModel.appSettings.baseCurrency,
                    appSettings: transactionsViewModel.appSettings,
                    availableCategories: expensePickerCategories,
                    customCategories: appCoordinator.categoriesViewModel.customCategories,
                    categoriesViewModel: appCoordinator.categoriesViewModel,
                    initialCategory: resolvedInitialCategory(for: loanInfo),
                    initialSubcategoryIds: resolvedInitialSubcategoryIds(for: loanInfo),
                    defaultSourceAccountId: suggestedSourceAccountId,
                    onRepayment: { result in
                        if let transaction = loansViewModel.makeEarlyRepayment(
                            accountId: account.id,
                            amount: result.amount,
                            date: result.date,
                            type: result.type,
                            sourceAccountId: result.sourceAccountId,
                            note: result.note,
                            category: result.category
                        ) {
                            Task {
                                do {
                                    _ = try await transactionStore.add(transaction)
                                    linkSubcategories(result.subcategoryIds, to: transaction)
                                    // Targeted recalc — only the source bank + loan change.
                                    transactionsViewModel.recalculateBalances(
                                        for: [result.sourceAccountId, account.id]
                                    )
                                } catch {
                                    logger.error("Failed to add early repayment transaction: \(error.localizedDescription)")
                                    showPaymentError(String(localized: "loan.earlyRepaymentFailed", defaultValue: "Early repayment failed. Please try again."))
                                }
                            }
                        } else {
                            // e.g. no rate to convert the repayment into the paying card's currency
                            showPaymentError(String(localized: "loan.earlyRepaymentFailed", defaultValue: "Early repayment failed. Please try again."))
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingRateChange) {
            if account.loanInfo != nil {
                LoanRateChangeView(
                    account: account,
                    onRateChanged: { effectiveFrom, annualRate, note in
                        loansViewModel.addLoanRateChange(
                            accountId: account.id,
                            effectiveFrom: effectiveFrom,
                            annualRate: annualRate,
                            note: note
                        )
                    }
                )
            }
        }
        .navigationDestination(isPresented: $showingLinkPayments) {
            LoanLinkPaymentsView(
                loan: account,
                loansViewModel: loansViewModel,
                transactionsViewModel: transactionsViewModel,
                categoriesViewModel: appCoordinator.categoriesViewModel,
                accountsViewModel: appCoordinator.accountsViewModel,
                balanceCoordinator: balanceCoordinator
            )
        }
        // Two genuinely different intents hide behind "delete a loan": retiring a loan
        // the user actually had (its payments are real expenses and must survive), and
        // removing one entered by mistake (its payments are noise). Asking is the only
        // way to tell them apart. The same alert as the accounts' "only the account" / "the
        // account and its transactions".
        .alert(String(localized: "loan.deleteTitle"), isPresented: $showingDeleteConfirmation) {
            Button(String(localized: "button.cancel"), role: .cancel) {}
            Button(String(localized: "loan.deleteKeepPayments"), role: .destructive) {
                HapticManager.warning()
                let payingAccounts = counterpartAccountIds(of: account.id)
                Task {
                    await loansViewModel.deleteLoanPreservingPayments(
                        account,
                        transactionStore: transactionStore
                    )
                    transactionsViewModel.recalculateBalances(for: payingAccounts)
                    dismiss()
                }
            }
            Button(String(localized: "loan.deleteWithPayments"), role: .destructive) {
                HapticManager.warning()
                let payingAccounts = counterpartAccountIds(of: account.id)
                Task {
                    await transactionStore.deleteTransactions(forAccountId: account.id)
                    loansViewModel.deleteLoan(account)
                    transactionsViewModel.recalculateBalances(for: payingAccounts)
                    dismiss()
                }
            }
        } message: {
            Text(String(localized: "loan.deleteMessage", defaultValue: "Payments made on this loan are real expenses on your bank accounts. You can keep them in history, or delete them along with the loan."))
        }
        .task(id: refreshTrigger) {
            await refreshTransactions()
        }
        .task(id: scheduleKey) {
            if let li = account.loanInfo {
                cachedSchedule = LoanPaymentService.generateAmortizationSchedule(loanInfo: li)
            }
        }
    }

    // MARK: - Hero helpers

    private func progressConfig(for account: Account) -> ProgressConfig? {
        guard let info = account.loanInfo, info.originalPrincipal > 0 else { return nil }
        let paid = NSDecimalNumber(decimal: info.originalPrincipal - info.remainingPrincipal).doubleValue
        let total = NSDecimalNumber(decimal: info.originalPrincipal).doubleValue
        return ProgressConfig(
            current: max(paid, 0),
            total: total,
            label: String(localized: "loan.paidOff", defaultValue: "Paid off"),
            color: Color.income
        )
    }

    /// This month's payment, for the hero badge and subtitle. Read from the live index, not
    /// `cachedTransactions`: that is empty until the refresh task runs and would flash
    /// "Not paid". Reading `transactions` re-renders on every add, edit and delete, and
    /// `currencyRatesVersion` once the rates a payment in another currency needs land.
    private func currentMonthStatus(for account: Account) -> LoanMonthStatus? {
        _ = transactionStore.transactions.count
        _ = transactionStore.currencyRatesVersion
        return LoanMonthStatusService.status(
            loan: account,
            loanTransactions: transactionStore.transactionsByAccount[account.id] ?? [],
            today: today,
            rates: RateSnapshot(),
            accountsById: transactionStore.accountById
        )
    }

    private func heroSubtitle(for account: Account, monthStatus: LoanMonthStatus?) -> String? {
        guard let info = account.loanInfo else { return nil }
        if info.isPaidOff {
            guard let lastPaymentDate = info.lastPaymentDate,
                  let date = DateFormatters.dateFormatter.date(from: lastPaymentDate) else {
                return String(localized: "loan.statusPaidOff", defaultValue: "Paid off")
            }
            return String(
                format: String(localized: "loan.closedOn", defaultValue: "Closed %@"),
                formatDate(date)
            )
        }
        // With a status, the next payment is the one still to make: this month's while unpaid
        // (even when overdue), next month's once paid.
        if let nextDate = monthStatus?.nextDueDate ?? LoanPaymentService.nextPaymentDate(loanInfo: info) {
            return String(
                format: String(localized: "loan.nextPayment", defaultValue: "Next payment: %@"),
                formatDate(nextDate)
            )
        }
        return info.bankName
    }

    // MARK: - Custom sections

    @ViewBuilder
    private func loanCustomSections(for account: Account) -> some View {
        VStack(spacing: AppSpacing.lg) {
            assetRow(for: account)
            if let loanInfo = account.loanInfo {
                // Payment breakdown is meaningless for installments (0% interest, fixed
                // principal-only splits) — hide it entirely for that loan type.
                if loanInfo.loanType != .installment {
                    paymentBreakdownCard(loanInfo: loanInfo, account: account)
                }
                statsCard(loanInfo: loanInfo, account: account)
                amortizationSection(loanInfo: loanInfo, account: account)
            }
        }
        .screenPadding()
    }

    // MARK: - Its asset

    /// The asset this loan bought (plan-assets-roadmap 1.2): its row opens it; without one,
    /// while the loan is owed, "Add asset" opens a new asset with the loan (Tenra Pro).
    @ViewBuilder
    private func assetRow(for account: Account) -> some View {
        let assetStore = appCoordinator.assetStore
        if let asset = assetStore.assets.first(where: { $0.linkedLoanAccountId == account.id }) {
            FormSection {
                UniversalRow(
                    String(localized: "loan.asset"),
                    icon: "house",
                    value: asset.name,
                    accessory: .navigation {
                        AssetDetailView(assetStore: assetStore, assetId: asset.id)
                            .environment(timeFilterManager)
                    }
                )
            }
        } else if !account.isPaidOffLoan {
            FormSection {
                UniversalRow(
                    String(localized: "loan.asset"),
                    icon: "house",
                    value: String(localized: "loan.asset.add"),
                    accessory: .action {
                        HapticManager.light()
                        if FreeLimit.assets.allowsAnother(kept: assetStore.held.count, isPro: PremiumManager.shared.isPro) {
                            showingAssetForm = true
                        } else {
                            showingAssetPaywall = true
                        }
                    }
                )
            }
        }
    }

    // MARK: - Payment Breakdown Card

    /// The header above the card, 12 pt over it, as a `FormSection`'s (DesignKit 8.6.0).
    private func paymentBreakdownCard(loanInfo: LoanInfo, account: Account) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "loan.currentPaymentBreakdown", defaultValue: "Current Payment Breakdown"))
            paymentBreakdownContent(loanInfo: loanInfo, account: account)
                .padding(AppSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()
        }
    }

    private func paymentBreakdownContent(loanInfo: LoanInfo, account: Account) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            if loanInfo.interestRateAnnual > 0, loanInfo.remainingPrincipal > 0 {
                let breakdown = LoanPaymentService.paymentBreakdown(
                    remainingPrincipal: loanInfo.remainingPrincipal,
                    annualRate: loanInfo.interestRateAnnual,
                    monthlyPayment: loanInfo.monthlyPayment
                )

                HStack(spacing: AppSpacing.lg) {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Text(String(localized: "loan.principalPortion", defaultValue: "Principal"))
                            .font(AppTypography.bodySmall)
                            .foregroundStyle(AppColors.Text.secondary)
                        FormattedAmountText(
                            amount: NSDecimalNumber(decimal: breakdown.principal).doubleValue,
                            currency: account.currency,
                            fontSize: AppTypography.body,
                            color: Color.income
                        )
                    }

                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Text(String(localized: "loan.interestPortion", defaultValue: "Interest"))
                            .font(AppTypography.bodySmall)
                            .foregroundStyle(AppColors.Text.secondary)
                        FormattedAmountText(
                            amount: NSDecimalNumber(decimal: breakdown.interest).doubleValue,
                            currency: account.currency,
                            fontSize: AppTypography.body,
                            color: AppColors.Text.primary
                        )
                    }

                    Spacer()
                }

                // Visual ratio bar
                let total = breakdown.principal + breakdown.interest
                if total > 0 {
                    let principalRatio = NSDecimalNumber(decimal: breakdown.principal / total).doubleValue
                    ProportionBar(
                        ratio: principalRatio,
                        leftColor: Color.income,
                        rightColor: AppColors.Text.primary
                    )
                }
            } else {
                // Installment — no interest
                Text(String(localized: "loan.noInterest", defaultValue: "Installment — no interest charged"))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
            }
        }
    }

    // MARK: - Stats Card

    /// The detail rows in a `FormSection`: the header 12 pt above the card, 12 pt above and below
    /// each row, the section's divider under each row's text (DesignKit 8.6.0).
    private func statsCard(loanInfo: LoanInfo, account: Account) -> some View {
        FormSection(header: String(localized: "loan.stats", defaultValue: "Statistics")) {
            UniversalRow(
                String(localized: "loan.originalAmount", defaultValue: "Original Amount"),
                icon: "banknote",
                config: .info,
                accessory: .amount(NSDecimalNumber(decimal: loanInfo.originalPrincipal).doubleValue, currency: account.currency)
            )

            if loanInfo.interestRateAnnual > 0 {
                UniversalRow(
                    String(localized: "loan.interestRate", defaultValue: "Interest Rate"),
                    icon: "percent",
                    config: .info,
                    accessory: .info("\(NumberDisplay.percent(NSDecimalNumber(decimal: loanInfo.interestRateAnnual).doubleValue, fractionDigits: 2)) \(String(localized: "loan.annual", defaultValue: "annual"))")
                )

                UniversalRow(
                    String(localized: "loan.totalInterestPaid", defaultValue: "Interest Paid"),
                    icon: "chart.bar.fill",
                    config: .info,
                    accessory: .amount(NSDecimalNumber(decimal: loanInfo.totalInterestPaid).doubleValue, currency: account.currency)
                )

                let totalInterest = cachedSchedule.reduce(Decimal(0)) { $0 + $1.interest }
                UniversalRow(
                    String(localized: "loan.projectedTotalInterest", defaultValue: "Total Interest (projected)"),
                    icon: "chart.line.uptrend.xyaxis",
                    config: .info,
                    accessory: .amount(NSDecimalNumber(decimal: totalInterest).doubleValue, currency: account.currency)
                )
            }

            UniversalRow(
                String(localized: "loan.term", defaultValue: "Term"),
                icon: "calendar",
                config: .info,
                accessory: .info(String(format: String(localized: "loan.termValue", defaultValue: "%d months"), loanInfo.termMonths))
            )

            UniversalRow(
                String(localized: "loan.paymentsMade", defaultValue: "Payments Made"),
                icon: "checkmark.circle",
                config: .info,
                accessory: .info("\(loanInfo.paymentsMade) / \(loanInfo.termMonths)")
            )

            let remaining = LoanPaymentService.remainingPayments(loanInfo: loanInfo)
            UniversalRow(
                String(localized: "loan.paymentsRemaining", defaultValue: "Remaining"),
                icon: "hourglass",
                config: .info,
                accessory: .info(String(format: String(localized: "loan.paymentsRemainingValue", defaultValue: "%d payments"), remaining))
            )

            UniversalRow(
                String(localized: "loan.endDate", defaultValue: "End Date"),
                icon: "calendar.badge.clock",
                config: .info,
                accessory: .info(formatDateString(loanInfo.endDate))
            )

            if !loanInfo.earlyRepayments.isEmpty {
                UniversalRow(
                    String(localized: "loan.earlyRepayments", defaultValue: "Early Repayments"),
                    icon: "bolt.fill",
                    config: .info,
                    accessory: .info("\(loanInfo.earlyRepayments.count)")
                )
            }
        }
    }

    // MARK: - Amortization Schedule

    private func amortizationSection(loanInfo: LoanInfo, account: Account) -> some View {
        let schedule = cachedSchedule
        let displayedEntries = showFullSchedule ? schedule : Array(schedule.prefix(6))

        // A `FormSection`: the header 12 pt above the card, the rows' own 12 pt, the section's
        // divider under each row's text, after its mark (DesignKit 8.6.0).
        return FormSection(header: String(localized: "loan.amortizationSchedule", defaultValue: "Amortization Schedule")) {
            if schedule.isEmpty {
                Text(String(localized: "loan.noSchedule", defaultValue: "No schedule available"))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, AppSpacing.md)
            } else {
                ForEach(displayedEntries) { entry in
                    AmortizationScheduleRow(entry: entry, currency: account.currency)
                        .contextMenu {
                            scheduleRowMenu(entry: entry, accountId: account.id)
                        }
                }

                if schedule.count > 6 && !showFullSchedule {
                    Button {
                        withAnimation(AppAnimation.contentSpring) {
                            showFullSchedule = true
                        }
                    } label: {
                        Text(String(format: String(localized: "loan.showAllPayments", defaultValue: "Show all %d payments"), schedule.count))
                            .font(AppTypography.bodySmall)
                            .foregroundStyle(AppColors.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, AppSpacing.md)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Long-press menu on a schedule row. Marking a payment paid also marks every
    /// earlier one (loan installments can't skip prior payments); the inverse
    /// clears this payment and all later ones.
    @ViewBuilder
    private func scheduleRowMenu(entry: LoanPaymentService.AmortizationEntry, accountId: String) -> some View {
        if entry.isPaid {
            Button {
                HapticManager.light()
                loansViewModel.markPaymentsPaid(accountId: accountId, upToPaymentNumber: entry.paymentNumber - 1)
            } label: {
                Label(
                    String(localized: "loan.markUnpaid", defaultValue: "Отметить неоплаченным"),
                    symbol: "circle"
                )
            }
        } else {
            Button {
                HapticManager.light()
                loansViewModel.markPaymentsPaid(accountId: accountId, upToPaymentNumber: entry.paymentNumber)
            } label: {
                Label(
                    String(localized: "loan.markPaid", defaultValue: "Отметить оплаченным"),
                    symbol: "checkmark.circle.fill"
                )
            }
        }
    }

    // MARK: - Toolbar menu

    @ViewBuilder
    private var loanToolbarMenu: some View {
        if let account = liveAccount {
            AskAssistantMenuItem(topic: .loan(name: account.name))
        }

        Button {
            HapticManager.selection()
            showingEditView = true
        } label: {
            Label(String(localized: "button.edit"), symbol: "pencil")
        }

        // Rate changes don't apply to installments (always 0% by definition), and are
        // meaningless once the debt is closed.
        if liveAccount?.loanInfo?.loanType != .installment, liveAccount?.isPaidOffLoan == false {
            Button {
                HapticManager.selection()
                showingRateChange = true
            } label: {
                Label(String(localized: "loan.changeRate"), symbol: "chart.line.uptrend.xyaxis")
            }
        }

        // Early Repayment intentionally omitted here — surfaced as the secondary
        // action button on the detail scaffold to avoid duplication.

        Button {
            HapticManager.selection()
            showingLinkPayments = true
        } label: {
            Label(String(localized: "loan.linkPayments"), symbol: "link.badge.plus")
        }

        Divider()

        Button(role: .destructive) {
            HapticManager.warning()
            showingDeleteConfirmation = true
        } label: {
            Label(String(localized: "button.delete"), symbol: "trash")
        }
    }

    // MARK: - Subcategories

    /// Tags a payment with the picked subcategories, linking each to the payment's expense
    /// category first, as the add form does: a tag picked on a loan payment then shows in that
    /// category's subcategory list too. Matched by name and expense type, since an income
    /// category may share the name.
    private func linkSubcategories(_ subcategoryIds: Set<String>, to transaction: Transaction) {
        guard !subcategoryIds.isEmpty else { return }
        let categoriesViewModel = appCoordinator.categoriesViewModel
        if let categoryId = categoriesViewModel.customCategories
            .first(where: { $0.name == transaction.category && $0.type == .expense })?.id {
            for subcategoryId in subcategoryIds {
                categoriesViewModel.linkSubcategoryToCategory(
                    subcategoryId: subcategoryId,
                    categoryId: categoryId
                )
            }
        }
        categoriesViewModel.linkSubcategoriesToTransaction(
            transactionId: transaction.id,
            subcategoryIds: Array(subcategoryIds)
        )
    }

    // MARK: - Formatters

    private func formatDate(_ date: Date) -> String {
        DateFormatters.day(date, includeYear: false)
    }

    private func formatDateString(_ dateStr: String) -> String {
        DateFormatters.displayString(from: dateStr)
    }
}

// MARK: - Previews

#Preview("Loan Detail") {
    let coordinator = AppCoordinator()
    let sampleLoan = Account(
        id: "preview-loan",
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
    )
    let _ = coordinator.transactionStore.addAccount(sampleLoan)

    NavigationStack {
        LoanDetailView(
            loansViewModel: coordinator.loansViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            balanceCoordinator: coordinator.balanceCoordinator,
            accountId: "preview-loan"
        )
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        .environment(TimeFilterManager())
    }
}

#Preview("Loan Detail - Not Found") {
    let coordinator = AppCoordinator()

    NavigationStack {
        LoanDetailView(
            loansViewModel: coordinator.loansViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            balanceCoordinator: coordinator.balanceCoordinator,
            accountId: "non-existent"
        )
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        .environment(TimeFilterManager())
    }
}
