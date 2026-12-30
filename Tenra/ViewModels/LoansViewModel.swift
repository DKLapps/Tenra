//
//  LoansViewModel.swift
//  Tenra
//
//  Created on 2026
//
//  ViewModel for managing loans (credits) and installments (рассрочки)

import Foundation
import SwiftUI
import Observation

@Observable
@MainActor
class LoansViewModel {
    // MARK: - Observable Properties

    /// Computed directly from accountsViewModel — always in sync (Phase 16 pattern), in the
    /// person's order (`Account.order`, the loans list's drag); loans never moved keep the order
    /// they were added in. Read unsorted, a drag saved its order and the list drew the old one
    /// again (the owner's check of build 65).
    var loans: [Account] {
        accountsViewModel.accounts.filter { $0.isLoan }.enumerated()
            .sorted { lhs, rhs in
                switch (lhs.element.order, rhs.element.order) {
                case let (left?, right?): return left != right ? left < right : lhs.offset < rhs.offset
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): return lhs.offset < rhs.offset
                }
            }
            .map(\.element)
    }

    /// Кредиты с непогашенным остатком. Это то, что пользователь считает «своими
    /// кредитами»: только они формируют общий долг, ежемесячный платёж, счётчик
    /// активных и попадают в Pay All.
    var activeLoans: [Account] {
        loans.filter { !$0.isPaidOffLoan }
    }

    /// Полностью погашенные кредиты — архив. Остаются доступны для просмотра
    /// (график, история платежей), но исключены из всех сводных чисел.
    var closedLoans: [Account] {
        loans.filter(\.isPaidOffLoan)
    }

    // MARK: - Dependencies

    @ObservationIgnored let repository: DataRepositoryProtocol
    @ObservationIgnored let accountsViewModel: AccountsViewModel

    /// Injected by AppCoordinator after init (late injection — intentionally observable)
    var balanceCoordinator: BalanceCoordinator?

    // MARK: - Initialization

    init(repository: DataRepositoryProtocol, accountsViewModel: AccountsViewModel) {
        self.repository = repository
        self.accountsViewModel = accountsViewModel
    }

    // MARK: - Loan Management

    /// Add a fully-formed loan Account (preserves computed fields in LoanInfo)
    func addLoanAccount(_ account: Account) {
        guard account.isLoan else { return }
        accountsViewModel.addLoanAccount(account)
    }

    func updateLoan(_ account: Account) {
        guard account.isLoan else { return }
        accountsViewModel.updateLoan(account)
    }

    func deleteLoan(_ account: Account) {
        accountsViewModel.deleteLoan(account)
    }

    /// Удаляет кредит, **сохраняя** его платежи в истории: каждый `.loanPayment` /
    /// `.loanEarlyRepayment` превращается обратно в обычный `.expense` на том банковском
    /// счёте, с которого реально ушли деньги.
    ///
    /// Причина: платежи по кредиту — это настоящие расходы пользователя. Удаление кредита
    /// вместе с ними (`deleteTransactions(forAccountId:)` матчит и `accountId`, и
    /// `targetAccountId`) стирало месяцы реальной истории по банковским счетам.
    ///
    /// Платежи без разрешимого банковского счёта удаляются: у них нет банковской «ноги»,
    /// они существовали только как запись на стороне кредита, и расходом стать не могут.
    /// Категория сохраняется только если она всё ещё есть в каталоге расходов —
    /// `TransactionStore.validate` отвергает `.expense` с несуществующей категорией.
    func deleteLoanPreservingPayments(
        _ account: Account,
        transactionStore: TransactionStore
    ) async {
        let loanId = account.id
        let linked = (transactionStore.transactionsByAccount[loanId] ?? [])
            .filter { $0.type == .loanPayment || $0.type == .loanEarlyRepayment }

        let expenseCategories = Set(
            transactionStore.categories.filter { $0.type == .expense }.map(\.name)
        )

        for tx in linked {
            // No resolvable bank leg — leave it pointing at the loan and let the
            // sweep below delete it.
            guard let bankAccountId = tx.accountId,
                  !bankAccountId.isEmpty,
                  bankAccountId != loanId,
                  let bankAccount = transactionStore.accountById[bankAccountId]
            else { continue }

            let resolvedCategory = expenseCategories.contains(tx.category) ? tx.category : ""

            let converted = Transaction(
                id: tx.id,
                date: tx.date,
                description: tx.description,
                amount: tx.amount,
                currency: tx.currency,
                convertedAmount: tx.convertedAmount,
                type: .expense,
                category: resolvedCategory,
                subcategory: tx.subcategory,
                accountId: bankAccountId,
                targetAccountId: nil,
                accountName: bankAccount.name,
                targetAccountName: nil,
                targetCurrency: tx.targetCurrency,
                targetAmount: tx.targetAmount,
                recurringSeriesId: tx.recurringSeriesId,
                recurringOccurrenceId: tx.recurringOccurrenceId,
                createdAt: tx.createdAt,
                isOneOff: tx.isOneOff
            )
            try? await transactionStore.update(converted)
        }

        // Anything still pointing at the loan (e.g. a transaction type we don't convert)
        // must go before the account does — a dangling targetAccountId fails validation
        // on the next edit of that row.
        await transactionStore.deleteTransactions(forAccountId: loanId)

        accountsViewModel.deleteLoan(account)
    }

    // MARK: - Interest Rate Management

    func addLoanRateChange(accountId: String, effectiveFrom: String, annualRate: Decimal, note: String? = nil) {
        guard var account = accountsViewModel.getAccount(by: accountId),
              var loanInfo = account.loanInfo else {
            return
        }

        // Add rate change to history
        loanInfo.interestRateHistory.append(RateChange(
            effectiveFrom: effectiveFrom,
            annualRate: annualRate,
            note: note
        ))
        loanInfo.interestRateAnnual = annualRate

        // Recalculate monthly payment for remaining term
        let remainingMonths = LoanPaymentService.remainingPayments(loanInfo: loanInfo)
        if remainingMonths > 0 {
            loanInfo.monthlyPayment = LoanPaymentService.calculateMonthlyPayment(
                principal: loanInfo.remainingPrincipal,
                annualRate: annualRate,
                termMonths: remainingMonths
            )
        }

        account.loanInfo = loanInfo
        // updateLoan (not updateAccount) so the loan account balance re-syncs to
        // remainingPrincipal — the single source of truth for loan debt.
        accountsViewModel.updateLoan(account)
    }

    // MARK: - Early Repayment

    func makeEarlyRepayment(
        accountId: String,
        amount: Decimal,
        date: String,
        type: EarlyRepaymentType,
        sourceAccountId: String,
        note: String? = nil,
        category: String? = nil
    ) -> Transaction? {
        // A payment can't be dated in the future: it reduces remainingPrincipal (and the
        // loan balance, via C-3) synchronously, which would drop the debt before the money
        // actually leaves the bank. Realized-excludes-future (M-3).
        guard LedgerPolicyRule.isRealized(DateFormatters.dateFormatter.date(from: date)) else {
            return nil
        }
        guard var account = accountsViewModel.getAccount(by: accountId),
              let loanInfo = account.loanInfo else {
            return nil
        }

        let sourceAccount = accountsViewModel.getAccount(by: sourceAccountId)

        let (transaction, updatedLoanInfo) = LoanPaymentService.createEarlyRepaymentTransaction(
            account: account,
            loanInfo: loanInfo,
            amount: amount,
            date: date,
            type: type,
            sourceAccountId: sourceAccountId,
            sourceAccountName: sourceAccount?.name,
            note: note,
            category: category
        )
        guard let repayment = Self.convertingSourceLeg(transaction, sourceCurrency: sourceAccount?.currency) else {
            return nil
        }

        account.loanInfo = updatedLoanInfo
        // updateLoan re-syncs the loan account balance to the new remainingPrincipal.
        accountsViewModel.updateLoan(account)

        return repayment
    }

    // MARK: - Manual Payment

    /// Record a manual loan payment from a source bank account.
    /// Returns the Transaction for the caller to persist via TransactionStore.
    func makeManualPayment(
        accountId: String,
        amount: Decimal,
        date: String,
        sourceAccountId: String,
        description: String? = nil,
        category: String? = nil
    ) -> Transaction? {
        // No future-dated payments — see makeEarlyRepayment (M-3).
        guard LedgerPolicyRule.isRealized(DateFormatters.dateFormatter.date(from: date)) else {
            return nil
        }
        guard var account = accountsViewModel.getAccount(by: accountId),
              let loanInfo = account.loanInfo else {
            return nil
        }

        let sourceAccount = accountsViewModel.getAccount(by: sourceAccountId)

        let (transaction, updatedLoanInfo) = LoanPaymentService.createManualPayment(
            account: account,
            loanInfo: loanInfo,
            paymentAmount: amount,
            dateStr: date,
            sourceAccountId: sourceAccountId,
            sourceAccountName: sourceAccount?.name,
            description: description,
            category: category
        )
        guard let payment = Self.convertingSourceLeg(transaction, sourceCurrency: sourceAccount?.currency) else {
            return nil
        }

        account.loanInfo = updatedLoanInfo
        // updateLoan re-syncs the loan account balance to the new remainingPrincipal.
        accountsViewModel.updateLoan(account)

        return payment
    }

    /// `transaction` (in the loan's currency) with `convertedAmount` set to what leaves the
    /// source account, in its currency. Without it a loan in another currency than the
    /// paying card took the raw amount off the card (a 500 USD payment as 500 ₸). Nil when
    /// no rate is cached; callers return before the loan's principal is touched.
    static func convertingSourceLeg(_ transaction: Transaction, sourceCurrency: String?) -> Transaction? {
        guard let sourceCurrency, sourceCurrency != transaction.currency else { return transaction }
        guard let inSource = CurrencyConverter.convertSync(
            amount: transaction.amount,
            from: transaction.currency,
            to: sourceCurrency
        ) else { return nil }
        return Transaction(
            id: transaction.id,
            date: transaction.date,
            description: transaction.description,
            amount: transaction.amount,
            currency: transaction.currency,
            convertedAmount: inSource,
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
    }

    // MARK: - Mark Payments Paid (no transactions)

    /// Marks the loan as paid up to and including `paymentNumber` — and every
    /// payment before it, since loan installments can't skip earlier ones. Pass
    /// `0` to reset to "nothing paid". Derives `remainingPrincipal`,
    /// `totalInterestPaid`, and `lastPaymentDate` from the amortization schedule
    /// so the result matches the row the user tapped. Creates NO transactions —
    /// for payments made outside the app (e.g. combined bank withdrawals that
    /// can't be linked 1:1 to this loan).
    ///
    /// Also writes `markedPaidThrough` (the last row marked paid), which is how this
    /// month's status knows the month was paid without a transaction: `lastPaymentDate`
    /// alone can't say, payments write it too.
    func markPaymentsPaid(accountId: String, upToPaymentNumber paymentNumber: Int) {
        guard var account = accountsViewModel.getAccount(by: accountId),
              var loanInfo = account.loanInfo else { return }

        let schedule = LoanPaymentService.generateAmortizationSchedule(loanInfo: loanInfo)
        let target = max(0, min(paymentNumber, schedule.count))

        loanInfo.paymentsMade = target
        if target == 0 {
            loanInfo.remainingPrincipal = loanInfo.originalPrincipal
            loanInfo.totalInterestPaid = 0
            loanInfo.lastPaymentDate = nil
            loanInfo.markedPaidThrough = nil
        } else {
            let entry = schedule[target - 1]
            loanInfo.remainingPrincipal = entry.remainingBalance
            loanInfo.totalInterestPaid = schedule.prefix(target).reduce(Decimal(0)) { $0 + $1.interest }
            loanInfo.lastPaymentDate = entry.date
            loanInfo.markedPaidThrough = entry.date
        }

        account.loanInfo = loanInfo
        // updateLoan re-syncs the loan account balance to the new remainingPrincipal.
        accountsViewModel.updateLoan(account)
    }

    // MARK: - Link Existing Transactions

    func linkTransactions(
        toLoan loanId: String,
        transactions: [Transaction],
        transactionStore: TransactionStore
    ) async throws {
        guard let loan = getLoan(by: loanId),
              loan.loanInfo != nil else {
            throw LoanLinkError.loanNotFound
        }

        let loanName = loan.name
        let sortedTransactions = transactions.sorted { $0.date < $1.date }

        // Convert each transaction to loanPayment.
        // Orientation contract: accountId = source bank, targetAccountId = loan
        // (mirrors `.expense` semantics — see LoanPaymentService docs).
        for tx in sortedTransactions {
            // Sanitize the source bank reference — drop it if the account no longer
            // exists, otherwise validate() throws on stale ids (e.g. user picked an
            // old expense whose source account was since deleted).
            let resolvedSourceAccountId: String?
            let resolvedSourceAccountName: String?
            if let originalAccountId = tx.accountId,
               !originalAccountId.isEmpty,
               transactionStore.accountById[originalAccountId] != nil {
                resolvedSourceAccountId = originalAccountId
                resolvedSourceAccountName = tx.accountName
            } else {
                resolvedSourceAccountId = nil
                resolvedSourceAccountName = nil
            }

            // Preserve the original expense category — the user already picked it
            // when recording the spend; converting to a loan payment shouldn't
            // overwrite that with a technical pseudo-category. The transaction
            // type itself (`type == .loanPayment`) is the source of truth.
            let updated = Transaction(
                id: tx.id,
                date: tx.date,
                description: tx.description,
                amount: tx.amount,
                currency: tx.currency,
                convertedAmount: tx.convertedAmount,
                type: .loanPayment,
                category: tx.category,
                subcategory: tx.subcategory,
                accountId: resolvedSourceAccountId,
                targetAccountId: loanId,
                accountName: resolvedSourceAccountName,
                targetAccountName: loanName,
                targetCurrency: tx.targetCurrency,
                targetAmount: tx.targetAmount,
                recurringSeriesId: tx.recurringSeriesId,
                recurringOccurrenceId: tx.recurringOccurrenceId,
                createdAt: tx.createdAt,
                isOneOff: tx.isOneOff
            )
            try await transactionStore.update(updated)
        }

        // Re-fetch loan after updates (balance may have changed during loop)
        guard var freshLoan = getLoan(by: loanId),
              var loanInfo = freshLoan.loanInfo else {
            throw LoanLinkError.loanNotFound
        }

        // Count ALL loanPayment transactions for this loan (including pre-existing ones).
        // Loan is the targetAccountId after orientation flip.
        // O(M) via `transactionsByAccount` index instead of O(N_tx) full scan.
        let allLoanPayments = (transactionStore.transactionsByAccount[loanId] ?? [])
            .filter { $0.type == .loanPayment }
            .sorted { $0.date < $1.date }

        // Pass actual payment amounts (converted to the loan's currency) so the principal
        // is reduced by what was really paid, not by the annuity monthlyPayment.
        let loanCurrency = freshLoan.currency
        let linkedPayments: [(date: String, amount: Decimal)] = allLoanPayments.map { tx in
            let amountInLoanCurrency: Double
            if tx.currency == loanCurrency {
                amountInLoanCurrency = tx.amount
            } else if let fx = CurrencyConverter.convertSync(amount: tx.amount, from: tx.currency, to: loanCurrency) {
                amountInLoanCurrency = fx
            } else {
                amountInLoanCurrency = tx.convertedAmount ?? tx.amount
            }
            return (date: tx.date, amount: Decimal(amountInLoanCurrency))
        }
        LoanPaymentService.recalculateAfterLinking(
            loanInfo: &loanInfo,
            linkedPayments: linkedPayments
        )

        freshLoan.loanInfo = loanInfo
        updateLoan(freshLoan)
    }

    enum LoanLinkError: LocalizedError {
        case loanNotFound

        var errorDescription: String? {
            switch self {
            case .loanNotFound:
                return String(localized: "loan.linkPayments.error.notFound", defaultValue: "Loan not found")
            }
        }
    }

    // MARK: - Helper Methods

    /// Get loan by ID
    func getLoan(by id: String) -> Account? {
        loans.first { $0.id == id }
    }

    /// Next payment date for a loan account
    func nextPaymentDate(for account: Account) -> Date? {
        guard let loanInfo = account.loanInfo else { return nil }
        return LoanPaymentService.nextPaymentDate(loanInfo: loanInfo)
    }

    /// Remaining payments count for a loan account
    func remainingPayments(for account: Account) -> Int {
        guard let loanInfo = account.loanInfo else { return 0 }
        return LoanPaymentService.remainingPayments(loanInfo: loanInfo)
    }

    /// Progress percentage (0.0 – 1.0) of principal paid off
    func progressPercentage(for account: Account) -> Double {
        guard let loanInfo = account.loanInfo else { return 0 }
        return LoanPaymentService.progressPercentage(loanInfo: loanInfo)
    }

    /// Payment breakdown for the current month (interest vs principal)
    func currentPaymentBreakdown(for account: Account) -> (interest: Decimal, principal: Decimal)? {
        guard let loanInfo = account.loanInfo, loanInfo.remainingPrincipal > 0 else { return nil }
        return LoanPaymentService.paymentBreakdown(
            remainingPrincipal: loanInfo.remainingPrincipal,
            annualRate: loanInfo.interestRateAnnual,
            monthlyPayment: loanInfo.monthlyPayment
        )
    }

    /// Total interest over life of loan
    func totalInterestOverLife(for account: Account) -> Decimal {
        guard let loanInfo = account.loanInfo else { return 0 }
        return LoanPaymentService.totalInterestOverLife(loanInfo: loanInfo)
    }
}
