//
//  IncomeRepairTests.swift
//  TenraTests
//
//  Recurring income saved as expenses by versions before 1.13: what the list holds, what the
//  accounts gain, and that only the ticked records change.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct IncomeRepairTests {

    private static func day(_ offset: Int) -> String {
        DateFormatters.dateFormatter.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date())!)
    }

    /// The store as an old version left it: a salary's series with two past occurrences and the
    /// planned one, all expenses, beside an expense series and a one-off expense.
    private func oldData() async throws -> TransactionFlowTestGraph {
        let graph = await TransactionFlowTestGraph.make()
        graph.store.addCategory(CustomCategory(name: "Salary", iconSource: .sfSymbol("banknote"), colorHex: "#22c55e", type: .income))
        func series(_ id: String, _ category: String) -> RecurringSeries {
            RecurringSeries(id: id, isActive: false, amount: 1_000, currency: "KZT", category: category,
                            description: category, accountId: "a1", frequency: .monthly, startDate: Self.day(-40))
        }
        try await graph.store.createSeries(series("pay", "Salary"))
        try await graph.store.createSeries(series("food", "Food"))
        func add(_ id: String, _ offset: Int, _ category: String, _ seriesId: String?) async throws {
            _ = try await graph.store.add(Transaction(
                id: id, date: Self.day(offset), description: category, amount: 1_000, currency: "KZT",
                type: .expense, category: category, accountId: "a1", recurringSeriesId: seriesId
            ))
        }
        try await add("pay-1", -40, "Salary", "pay")
        try await add("pay-2", -10, "Salary", "pay")
        try await add("pay-next", 20, "Salary", "pay")
        try await add("food-1", -5, "Food", "food")
        try await add("coffee", -1, "Food", nil)
        return graph
    }

    @Test("The list holds the income series' expenses, the newest first, and nothing else")
    func list() async throws {
        let graph = try await oldData()
        #expect(graph.store.incomeSavedAsExpense().map(\.id) == ["pay-next", "pay-2", "pay-1"])
    }

    @Test("An account gains twice each past amount; the planned one adds nothing yet")
    func balanceChange() async throws {
        let graph = try await oldData()
        let changes = graph.store.balanceChange(savingAsIncome: graph.store.incomeSavedAsExpense())
        #expect(changes.map(\.amount) == [4_000])
        #expect(graph.store.balanceChange(savingAsIncome: []).isEmpty)
    }

    @Test("The ticked records become income and the balance follows; the rest stay")
    func fix() async throws {
        let graph = try await oldData()
        let before = try #require(graph.balance.balances["a1"])

        #expect(await graph.store.saveAsIncome(ids: ["pay-2", "pay-next", "coffee"]) == 2)

        #expect(graph.store.transactionById["pay-2"]?.type == .income)
        #expect(graph.store.transactionById["pay-next"]?.type == .income)
        #expect(graph.store.transactionById["pay-1"]?.type == .expense)
        #expect(graph.store.transactionById["coffee"]?.type == .expense)
        #expect(graph.store.transactionById["pay-2"]?.recurringSeriesId == "pay")
        #expect(graph.balance.balances["a1"] == before + 2_000)
        #expect(graph.store.incomeSavedAsExpense().map(\.id) == ["pay-1"])
    }

    @Test("A name both kinds share is left alone unless the series has an income")
    func sharedName() async throws {
        let graph = try await oldData()
        graph.store.addCategory(CustomCategory(name: "Salary", iconSource: .sfSymbol("banknote"), colorHex: "#22c55e", type: .expense))
        #expect(graph.store.incomeSavedAsExpense().isEmpty)
    }
}
