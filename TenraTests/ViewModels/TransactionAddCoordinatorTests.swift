//
//  TransactionAddCoordinatorTests.swift
//  TenraTests
//
//  Characterizes the main add-transaction flow, which had no tests: validation,
//  the saved transaction, the recurring branch, and the rating-prompt counter
//  (the counter bug fixed on 2026-09-24 lived here unnoticed).
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct TransactionAddCoordinatorTests {

    private func coordinator(_ graph: TransactionFlowTestGraph, category: String = "Food") -> TransactionAddCoordinator {
        TransactionAddCoordinator(
            category: category,
            type: .expense,
            currency: "KZT",
            transactionsViewModel: graph.transactions,
            categoriesViewModel: graph.categories,
            accountsViewModel: graph.accounts,
            transactionStore: graph.store
        )
    }

    @Test func validExpenseIsSavedAndCounted() async {
        let graph = await TransactionFlowTestGraph.make()
        let add = coordinator(graph)
        add.formData.amountText = "1500"
        add.formData.accountId = "a1"
        let countBefore = TransactionFlowTestGraph.ratingTxCount

        let result = await add.save()

        #expect(result.isValid)
        #expect(graph.store.transactions.count == 1)
        let saved = graph.store.transactions.first
        #expect(saved?.amount == 1500)
        #expect(saved?.category == "Food")
        #expect(saved?.accountId == "a1")
        #expect(saved?.type == .expense)
        #expect(TransactionFlowTestGraph.ratingTxCount == countBefore + 1)
    }

    @Test func emptyAmountIsRejected() async {
        let graph = await TransactionFlowTestGraph.make()
        let add = coordinator(graph)
        add.formData.amountText = ""
        add.formData.accountId = "a1"

        let result = await add.save()

        #expect(!result.isValid)
        #expect(graph.store.transactions.isEmpty)
    }

    /// What the account's card promises: an expense takes from it, an income adds, each in the
    /// account's currency; nothing without an amount or a rate, or for a day still to come.
    @Test func balanceAfterSaving() async throws {
        let graph = await TransactionFlowTestGraph.make()
        let add = coordinator(graph)
        let kzt = Account(id: "a", name: "A", currency: "KZT")
        let usd = Account(id: "b", name: "B", currency: "USD")
        #expect(add.balanceAfter(of: kzt, from: 1_000) == nil)
        add.formData.amountText = "500"
        #expect(add.balanceAfter(of: kzt, from: 1_000) == 500)
        // More than there is: below zero, not cut at zero.
        #expect(add.balanceAfter(of: kzt, from: 200) == -300)
        #expect(add.balanceAfter(of: usd, from: 10) { amount, _, _ in amount / 500 } == 9)
        #expect(add.balanceAfter(of: usd, from: 10) { _, _, _ in nil } == nil)
        add.formData.type = .income
        #expect(add.balanceAfter(of: kzt, from: 1_000) == 1_500)
        add.formData.selectedDate = try #require(Calendar.current.date(byAdding: .day, value: 1, to: Date()))
        #expect(add.balanceAfter(of: kzt, from: 1_000) == nil)
    }

    @Test func missingAccountIsRejected() async {
        let graph = await TransactionFlowTestGraph.make()
        let add = coordinator(graph)
        add.formData.amountText = "1500"
        add.formData.accountId = nil

        let result = await add.save()

        #expect(!result.isValid)
        if case .accountNotSelected = result.errors.first {} else {
            Issue.record("expected accountNotSelected, got \(result.errors)")
        }
    }

    @Test func unknownAccountIsRejected() async {
        let graph = await TransactionFlowTestGraph.make()
        let add = coordinator(graph)
        add.formData.amountText = "1500"
        add.formData.accountId = "missing"

        let result = await add.save()

        if case .accountNotFound = result.errors.first {} else {
            Issue.record("expected accountNotFound, got \(result.errors)")
        }
    }

    @Test func recurringMonthlyCreatesSeriesAndCountsOnce() async {
        let graph = await TransactionFlowTestGraph.make()
        let add = coordinator(graph)
        add.formData.amountText = "4990"
        add.formData.accountId = "a1"
        add.formData.recurring = .frequency(.monthly)
        let countBefore = TransactionFlowTestGraph.ratingTxCount

        let result = await add.save()

        #expect(result.isValid)
        #expect(graph.store.recurringStore.recurringSeries.count == 1)
        #expect(graph.store.transactions.contains { $0.recurringSeriesId != nil })
        #expect(TransactionFlowTestGraph.ratingTxCount == countBefore + 1)
    }

    /// The recurring branch saves no separate one-off: the series' occurrence on the chosen
    /// date is the user's transaction, with the selected subcategory (Red Flag 5).
    @Test func recurringAddLeavesOneLinkedTransactionOnTheChosenDate() async {
        let graph = await TransactionFlowTestGraph.make()
        graph.store.addSubcategory(Subcategory(id: "s1", name: "Coffee"))
        let add = coordinator(graph)
        add.formData.amountText = "1500"
        add.formData.accountId = "a1"
        add.formData.subcategoryIds = ["s1"]
        add.formData.recurring = .frequency(.monthly)
        let chosenDate = DateFormatters.dateFormatter.string(from: add.formData.selectedDate)

        let result = await add.save()

        #expect(result.isValid)
        let onChosenDate = graph.store.transactions.filter { $0.date == chosenDate }
        #expect(onChosenDate.count == 1, "one transaction for the first occurrence")
        let first = onChosenDate.first
        #expect(first?.recurringSeriesId != nil)
        let firstSubcategoryIds = first.flatMap { graph.store.subcategoryIdsByTransactionId[$0.id] }
        #expect(firstSubcategoryIds == ["s1"])
        #expect(graph.store.transactions.count == 2, "plus the next occurrence, generated ahead")
    }

    // MARK: - Closing without saving

    /// What holds the form against a missed swipe: what was typed or picked, never what Tenra
    /// fills in by itself (the suggested account, its currency).
    @Test func onlyWhatThePersonEnteredIsUnsaved() async {
        let graph = await TransactionFlowTestGraph.make()
        let add = coordinator(graph)
        #expect(!add.hasUnsavedInput)

        add.formData.accountId = "a1"
        add.updateCurrencyForSelectedAccount()
        #expect(!add.hasUnsavedInput, "the suggested account is not the person's input")

        add.formData.amountText = "0"
        #expect(!add.hasUnsavedInput)
        add.formData.amountText = "1500"
        #expect(add.hasUnsavedInput)
        add.formData.amountText = ""
        #expect(!add.hasUnsavedInput, "a cleared amount is nothing typed")

        add.formData.description = "  "
        #expect(!add.hasUnsavedInput)
        add.formData.description = "Lunch"
        #expect(add.hasUnsavedInput)
        add.formData.description = ""

        add.formData.subcategoryIds = ["s1"]
        #expect(add.hasUnsavedInput)
        add.formData.subcategoryIds = []
        add.formData.recurring = .frequency(.monthly)
        #expect(add.hasUnsavedInput)
    }

    /// An asset's sale fills the form in: that is no input until the person changes it.
    @Test func aPrefilledFormStartsUnchanged() async {
        let graph = await TransactionFlowTestGraph.make()
        let add = TransactionAddCoordinator(
            category: "Food",
            type: .expense,
            currency: "KZT",
            transactionsViewModel: graph.transactions,
            categoriesViewModel: graph.categories,
            accountsViewModel: graph.accounts,
            transactionStore: graph.store,
            prefill: .init(amount: 2_500_000, date: Date(), description: "Car")
        )
        #expect(!add.hasUnsavedInput)
        add.formData.amountText = "2500000.00"
        #expect(!add.hasUnsavedInput, "the same amount written another way")
        add.formData.amountText = "2400000"
        #expect(add.hasUnsavedInput)
    }
}
