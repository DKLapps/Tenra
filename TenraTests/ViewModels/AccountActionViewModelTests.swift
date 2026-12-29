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
        #expect(vm.availableSourceAccounts.map(\.id) == ["card", "d1"])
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

    /// The carousels write the selection, then call back.
    private func pickSource(_ id: String, in vm: AccountActionViewModel) {
        vm.selectedSourceAccountId = id
        vm.handleSourceSelectionChange()
    }

    private func pickTarget(_ id: String, in vm: AccountActionViewModel) {
        vm.selectedTargetAccountId = id
        vm.handleTargetSelectionChange()
    }

    @Test("a picked end leaves the other one and the amount alone, and the same account at both is nudged apart")
    func pickingAnEnd() {
        withTransfer { vm in
            vm.amountText = "5000"
            pickTarget("c", in: vm)
            #expect(vm.selectedSourceAccountId == "a")
            #expect(vm.selectedTargetAccountId == "c")
            pickSource("b", in: vm)
            #expect(vm.selectedSourceAccountId == "b")
            #expect(vm.selectedTargetAccountId == "c")
            #expect(vm.selectedCurrency == "USD")
            #expect(vm.amountText == "5000")
            pickTarget("b", in: vm)
            #expect(vm.selectedSourceAccountId == "c")
            #expect(vm.selectedTargetAccountId == "b")
        }
    }

    @Test("a swap with nothing typed takes the new source's currency, and twice brings it back")
    func swappingEmptyTransfer() {
        withTransfer { vm in
            pickTarget("b", in: vm)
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

    @Test("a swap keeps the typed amount in its currency, and a new target after it does too")
    func swappingKeepsTheAmount() {
        withTransfer { vm in
            pickTarget("b", in: vm)
            vm.amountText = "10000"
            #expect(vm.equivalentCurrency == "USD")
            vm.swapTransferEnds()
            #expect(vm.selectedSourceAccountId == "b")
            #expect(vm.amountText == "10000")
            #expect(vm.selectedCurrency == "KZT")
            // The line under the amount still shows the other currency, now the source's.
            #expect(vm.equivalentCurrency == "USD")
            pickTarget("c", in: vm)
            #expect(vm.selectedCurrency == "KZT")
        }
    }

    @Test("a top-up has nothing to swap")
    func topUpHasNoSwap() {
        withTransfer { vm in
            #expect(vm.canSwapTransferEnds)
            vm.selectedAction = .income
            #expect(!vm.canSwapTransferEnds)
            vm.swapTransferEnds()
            #expect(vm.selectedTargetAccountId == "a")
        }
    }

    @Test("what a balance becomes: each account in its own currency, nothing without an amount or a rate")
    func balanceAfter() {
        withTransfer { vm in
            let kzt = Account(id: "a", name: "A", currency: "KZT")
            let usd = Account(id: "b", name: "B", currency: "USD")
            #expect(vm.balanceAfter(.source, of: kzt, from: 1_000) == nil)
            vm.amountText = "500"
            #expect(vm.balanceAfter(.source, of: kzt, from: 1_000) == 500)
            #expect(vm.balanceAfter(.target, of: kzt, from: 1_000) == 1_500)
            // More than there is: below zero, not cut at zero.
            #expect(vm.balanceAfter(.source, of: kzt, from: 200) == -300)
            #expect(vm.balanceAfter(.target, of: usd, from: 10) { amount, _, _ in amount / 500 } == 11)
            #expect(vm.balanceAfter(.target, of: usd, from: 10) { _, _, _ in nil } == nil)
        }
    }

    @Test("closing asks about a typed amount, a description or subcategories, not about the cards")
    func unsavedInput() {
        withTransfer { vm in
            #expect(!vm.hasUnsavedInput)
            vm.swapTransferEnds()
            #expect(!vm.hasUnsavedInput)
            vm.amountText = "500"
            #expect(vm.hasUnsavedInput)
            vm.amountText = ""
            vm.descriptionText = " "
            #expect(!vm.hasUnsavedInput)
            vm.descriptionText = "Rent"
            #expect(vm.hasUnsavedInput)
            vm.descriptionText = ""
            vm.selectedSubcategoryIds = ["s1"]
            #expect(vm.hasUnsavedInput)
        }
    }
}
