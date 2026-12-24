//
//  AccountActionViewModelTests.swift
//  TenraTests
//
//  Unit tests for AccountActionViewModel default-action selection.
//

import Testing
import Foundation
@testable import Tenra

// `.sharedProcessState`: AppCoordinator() builds the formats store, which publishes
// `FormatSettings.snapshot`.
@Suite("AccountActionViewModel.defaultAction", .sharedProcessState)
@MainActor
struct AccountActionViewModelTests {

    private func regularAccount(id: String = "a1") -> Account {
        Account(id: id, name: "Bank", currency: "KZT", iconSource: nil, initialBalance: 100_000)
    }

    private func depositAccount(id: String = "d1") -> Account {
        Account(
            id: id, name: "Savings", currency: "KZT", iconSource: nil,
            depositInfo: DepositInfo(
                bankName: "T",
                initialPrincipal: 100_000,
                capitalizationEnabled: false,
                interestRateAnnual: 0,
                interestRateHistory: [RateChange(effectiveFrom: "2020-01-01", annualRate: 0)],
                interestPostingDay: 1,
                lastInterestCalculationDate: "2020-01-01",
                lastInterestPostingMonth: "2020-01-01",
                interestAccruedForCurrentPeriod: 0,
                startDate: "2020-01-01"
            ),
            initialBalance: 100_000
        )
    }

    @Test("regular account defaults to .transfer when defaultAction is nil")
    func regularAccount_defaultsToTransfer() {
        let coord = AppCoordinator()
        let vm = AccountActionViewModel(
            account: regularAccount(),
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: nil
        )
        #expect(vm.selectedAction == .transfer)
    }

    @Test("deposit defaults to .transfer when defaultAction is nil")
    func depositAccount_defaultsToTransfer() {
        let coord = AppCoordinator()
        let vm = AccountActionViewModel(
            account: depositAccount(),
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: nil
        )
        #expect(vm.selectedAction == .transfer)
    }

    @Test("explicit defaultAction overrides per-account default")
    func explicitDefaultActionOverrides() {
        let coord = AppCoordinator()
        let vm = AccountActionViewModel(
            account: depositAccount(),
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: .transfer
        )
        #expect(vm.selectedAction == .transfer)
    }

    // MARK: - Income categories (top-up)

    @Test("a new income category with no transactions is offered for top-up")
    func newIncomeCategoryIsOffered() {
        let coord = AppCoordinator()
        let saved = coord.transactionStore.categories
        defer { coord.transactionStore.categories = saved }
        coord.transactionStore.categories = [
            CustomCategory(name: "Salary", colorHex: "#16a34a", type: .income, order: 1),
            CustomCategory(name: "Bonus", colorHex: "#16a34a", type: .income, order: 0),
            CustomCategory(name: "Food", colorHex: "#22c55e", type: .expense, order: 0)
        ]
        let vm = AccountActionViewModel(
            account: regularAccount(),
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: .income
        )
        #expect(vm.incomeCategories == ["Bonus", "Salary"])
        #expect(vm.selectedCategory == "Bonus")
    }

    // MARK: - Subcategory tags (top-up)

    @Test("switching action drops the picked subcategories")
    func switchingActionClearsSubcategories() {
        let coord = AppCoordinator()
        let vm = AccountActionViewModel(
            account: regularAccount(),
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: .income
        )
        vm.selectedSubcategoryIds = ["sub-1", "sub-2"]

        vm.selectedAction = .transfer
        #expect(vm.selectedSubcategoryIds.isEmpty)
    }

    @Test("changing the income category drops the picked subcategories")
    func changingCategoryClearsSubcategories() {
        let coord = AppCoordinator()
        let vm = AccountActionViewModel(
            account: regularAccount(),
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: .income
        )
        vm.selectedSubcategoryIds = ["sub-1"]

        vm.handleCategorySelectionChange()
        #expect(vm.selectedSubcategoryIds.isEmpty)
    }

    @Test("subcategory picker stays hidden for transfers")
    func transferHasNoSubcategoryPicker() {
        let coord = AppCoordinator()
        let vm = AccountActionViewModel(
            account: regularAccount(),
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: .transfer
        )
        vm.selectedCategory = "Salary"
        #expect(vm.selectedCategoryId == nil)
    }

    // MARK: - Loans stay out of transfers and top-ups

    /// A loan is paid through its own screen (`LoanPaymentView`): its balance is
    /// `remainingPrincipal`, never a sum of transfer legs, so neither carousel offers it,
    /// and the default target never lands on it.
    @Test("transfer and top-up offer accounts and deposits, never a loan")
    func loansAreNotOffered() {
        let coord = AppCoordinator()
        let saved = coord.transactionStore.accounts
        defer { coord.transactionStore.accounts = saved }
        let card = Account(id: "card", name: "Card", currency: "KZT", order: 0)
        let loan = Account(id: "loan", name: "Loan", currency: "KZT", loanInfo: LoanInfo(
            bankName: "Bank", loanType: .annuity, originalPrincipal: 1_000_000, remainingPrincipal: 500_000,
            interestRateAnnual: 12, termMonths: 24, startDate: "2020-01-01", paymentDay: 10
        ), order: 1)
        var deposit = depositAccount()
        deposit.order = 2
        coord.transactionStore.accounts = [card, loan, deposit]

        let vm = AccountActionViewModel(
            account: card,
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: .transfer
        )
        #expect(vm.pickableAccounts(for: .source).map(\.id) == ["card"])
        #expect(vm.pickableAccounts(for: .target).map(\.id) == ["d1"])
        #expect(vm.availableTargetAccounts.map(\.id) == ["card", "d1"])
        #expect(vm.selectedTargetAccountId == "d1")

        vm.selectedTargetAccountId = "card"
        vm.handleTargetSelectionChange()
        #expect(vm.selectedSourceAccountId == "d1")
    }

    // MARK: - The transfer's ends

    /// Three accounts, a transfer out of the first one, restored after `body`.
    private func withTransfer(_ body: (AccountActionViewModel) -> Void) {
        let coord = AppCoordinator()
        let saved = coord.transactionStore.accounts
        defer { coord.transactionStore.accounts = saved }
        coord.transactionStore.accounts = [
            Account(id: "a", name: "A", currency: "KZT", order: 0),
            Account(id: "b", name: "B", currency: "USD", order: 1),
            Account(id: "c", name: "C", currency: "KZT", order: 2),
        ]
        body(AccountActionViewModel(
            account: coord.transactionStore.accounts[0],
            accountsViewModel: coord.accountsViewModel,
            transactionsViewModel: coord.transactionsViewModel,
            categoriesViewModel: coord.categoriesViewModel,
            defaultAction: .transfer
        ))
    }

    @Test("a picked end leaves the other one and the amount alone, and is not offered to it")
    func pickingAnEnd() {
        withTransfer { vm in
            vm.amountText = "5000"
            vm.pick("c", for: .target)
            #expect(vm.selectedSourceAccountId == "a")
            #expect(vm.selectedTargetAccountId == "c")
            vm.pick("b", for: .source)
            #expect(vm.selectedSourceAccountId == "b")
            #expect(vm.selectedTargetAccountId == "c")
            #expect(vm.selectedCurrency == "USD")
            #expect(vm.amountText == "5000")
            #expect(vm.pickableAccounts(for: .source).map(\.id) == ["a", "b"])
            #expect(vm.pickableAccounts(for: .target).map(\.id) == ["a", "c"])
        }
    }

    @Test("a swap turns the transfer around, and twice brings it back")
    func swappingEnds() {
        withTransfer { vm in
            vm.pick("b", for: .target)
            vm.swapTransferEnds()
            #expect(vm.selectedSourceAccountId == "b")
            #expect(vm.selectedTargetAccountId == "a")
            #expect(vm.selectedCurrency == "USD")
            vm.swapTransferEnds()
            #expect(vm.selectedSourceAccountId == "a")
            #expect(vm.selectedTargetAccountId == "b")
            #expect(vm.selectedCurrency == "KZT")
        }
    }

    @Test("what is left counts the amount in the account's currency, and is unknown without a rate")
    func remainingBalance() {
        withTransfer { vm in
            #expect(vm.remainingBalance(from: 1_000) { amount, _, _ in amount } == 1_000)
            vm.amountText = "300"
            #expect(vm.remainingBalance(from: 1_000) { amount, _, _ in amount } == 700)
            #expect(vm.remainingBalance(from: 1_000) { amount, _, _ in amount * 2 } == 400)
            #expect(vm.remainingBalance(from: 1_000) { _, _, _ in nil } == nil)
        }
    }
}
