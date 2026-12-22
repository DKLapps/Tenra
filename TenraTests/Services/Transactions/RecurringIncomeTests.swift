//
//  RecurringIncomeTests.swift
//  TenraTests
//
//  The generator wrote every occurrence as an expense, a salary included: 500 000 a month
//  took 500 000 off the balance. An occurrence follows the type of the series' category, or
//  the type the form was opened with when both an income and an expense category have the name.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct RecurringIncomeTests {

    private static func date(monthsAgo: Int) -> String {
        DateFormatters.dateFormatter.string(from: Calendar.current.date(byAdding: .month, value: -monthsAgo, to: Date())!)
    }

    private static func category(_ name: String, _ type: TransactionType) -> CustomCategory {
        CustomCategory(name: name, iconSource: .sfSymbol("banknote"), colorHex: "#22c55e", type: type)
    }

    private static func series(category: String, startDate: String) -> RecurringSeries {
        RecurringSeries(
            amount: 500_000, currency: "KZT", category: category, description: "Pay",
            accountId: "a1", frequency: .monthly, startDate: startDate
        )
    }

    private func adder(_ graph: TransactionFlowTestGraph, category: String, type: TransactionType) -> TransactionAddCoordinator {
        TransactionAddCoordinator(
            category: category, type: type, currency: "KZT",
            transactionsViewModel: graph.transactions, categoriesViewModel: graph.categories,
            accountsViewModel: graph.accounts, transactionStore: graph.store
        )
    }

    @Test("A series in an income category generates income, past and ahead")
    func incomeSeriesGeneratesIncome() async throws {
        let graph = await TransactionFlowTestGraph.make()
        graph.store.addCategory(Self.category("Salary", .income))

        try await graph.store.createSeries(Self.series(category: "Salary", startDate: Self.date(monthsAgo: 2)))

        #expect(graph.store.transactions.count == 4, "two months back, today and the next one")
        #expect(graph.store.transactions.allSatisfy { $0.type == .income })
    }

    @Test("A recurring income from the add form is income and raises the balance")
    func recurringIncomeFromTheFormRaisesTheBalance() async throws {
        let graph = await TransactionFlowTestGraph.make()
        graph.store.addCategory(Self.category("Salary", .income))
        let add = adder(graph, category: "Salary", type: .income)
        add.formData.amountText = "500000"
        add.formData.accountId = "a1"
        add.formData.recurring = .frequency(.monthly)

        let result = await add.save()

        #expect(result.isValid)
        #expect(graph.store.transactions.count == 2)
        #expect(graph.store.transactions.allSatisfy { $0.type == .income })
        #expect(graph.balance.balances["a1"] == 500_000)
    }

    @Test("A name both types share: the form's type decides, and later occurrences follow the series")
    func sharedNameFollowsTheForm() async throws {
        let graph = await TransactionFlowTestGraph.make()
        graph.store.addCategory(Self.category("Other", .income))
        graph.store.addCategory(Self.category("Other", .expense))

        let income = adder(graph, category: "Other", type: .income)
        income.formData.amountText = "1000"
        income.formData.accountId = "a1"
        income.formData.recurring = .frequency(.monthly)
        #expect(await income.save().isValid)
        #expect(graph.store.transactions.allSatisfy { $0.type == .income })

        // The next occurrence is gone (deleted by hand): the horizon pass makes it again, as income.
        let today = DateFormatters.dateFormatter.string(from: Date())
        let ahead = try #require(graph.store.transactions.first { $0.date > today })
        let seriesId = try #require(ahead.recurringSeriesId)
        try await graph.store.delete(ahead)
        graph.store.recurringStore.removeOccurrences(seriesId: seriesId, afterDate: Calendar.current.startOfDay(for: Date()))
        await graph.store.extendAllActiveSeriesHorizons()
        let again = try #require(graph.store.transactions.first { $0.date > today })
        #expect(again.type == .income)
    }

    @Test("An income made recurring on the edit screen repeats as income")
    func incomeMadeRecurringRepeatsAsIncome() async throws {
        let graph = await TransactionFlowTestGraph.make()
        graph.store.addCategory(Self.category("Salary", .income))
        let today = DateFormatters.dateFormatter.string(from: Date())
        let first = try await graph.store.add(Transaction(
            id: "t1", date: today, description: "Pay", amount: 500_000, currency: "KZT",
            type: .income, category: "Salary", accountId: "a1"
        ))

        try await graph.store.createSeries(Self.series(category: "Salary", startDate: today), firstOccurrence: first)

        #expect(graph.store.transactions.count == 2)
        #expect(graph.store.transactions.allSatisfy { $0.type == .income })
    }

    @Test("Deleting only the category leaves its series an income")
    func deletedCategoryKeepsTheType() async throws {
        let graph = await TransactionFlowTestGraph.make()
        let salary = Self.category("Salary", .income)
        graph.store.addCategory(salary)
        try await graph.store.createSeries(Self.series(category: "Salary", startDate: Self.date(monthsAgo: 1)))

        graph.store.deleteCategory(salary.id)

        let series = try #require(graph.store.recurringSeries.first)
        #expect(graph.store.occurrenceType(of: series) == .income)
    }

    @Test("Deleting a category with its transactions stops its series, not the other kind's")
    func deletedTransactionsStopTheSeries() async throws {
        let graph = await TransactionFlowTestGraph.make()
        graph.store.addCategory(Self.category("Other", .income))
        graph.store.addCategory(Self.category("Other", .expense))
        let start = Self.date(monthsAgo: 1)
        try await graph.store.createSeries(Self.series(category: "Other", startDate: start), type: .income)
        try await graph.store.createSeries(Self.series(category: "Other", startDate: start), type: .expense)

        await graph.store.deleteTransactions(forCategoryName: "Other", type: .income)

        #expect(graph.store.recurringSeries.filter(\.isActive).count == 1)
        #expect(!graph.store.transactions.isEmpty)
        #expect(graph.store.transactions.allSatisfy { $0.type == .expense })
    }

    @Test("An expense category still repeats as an expense")
    func expenseSeriesStaysExpense() async throws {
        let graph = await TransactionFlowTestGraph.make()
        try await graph.store.createSeries(Self.series(category: "Food", startDate: Self.date(monthsAgo: 1)))
        #expect(graph.store.transactions.count == 3)
        #expect(graph.store.transactions.allSatisfy { $0.type == .expense })
    }
}
