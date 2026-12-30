//
//  RecurringPaymentsCardTests.swift
//  TenraTests
//
//  "Regular payments" is what goes out regularly. A repeating salary used to be added to the rent and
//  the subscriptions: 650 000 a month for someone who pays 152 500.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
struct RecurringPaymentsCardTests {

    private static let categories = [
        CustomCategory(id: "home", name: "Home", colorHex: "#a855f7", type: .expense),
        CustomCategory(id: "fun", name: "Fun", colorHex: "#22c55e", type: .expense),
        CustomCategory(id: "salary", name: "Salary", colorHex: "#3b82f6", type: .income)
    ]

    private static func series(
        _ id: String, _ amount: Decimal, _ category: String, to target: String? = nil,
        kind: RecurringSeriesKind = .generic, isActive: Bool = true
    ) -> RecurringSeries {
        RecurringSeries(
            id: id, isActive: isActive, amount: amount, currency: "KZT", category: category, description: id,
            accountId: "card", targetAccountId: target, frequency: .monthly, startDate: "2026-01-01", kind: kind
        )
    }

    private static let rent = series("rent", 150_000, "Home")
    private static let music = series("music", 2_500, "Fun", kind: .subscription)
    private static let salary = series("salary", 500_000, "Salary")

    private func regular(_ series: [RecurringSeries], _ granularity: InsightGranularity = .month) -> Insight? {
        InsightsService(
            filterService: TransactionFilterService(),
            queryService: TransactionQueryService(),
            budgetService: CategoryBudgetService(store: nil)
        ).generateRecurringInsights(
            baseCurrency: "KZT", granularity: granularity, recurringSeries: series, categories: Self.categories
        ).first
    }

    @Test("A repeating salary is not added to the rent and the subscription")
    func salaryIsNoPayment() throws {
        let card = try #require(regular([Self.salary, Self.rent, Self.music]))
        #expect(card.metric.value == 152_500)
        guard case .recurringList(let items) = card.detailData else {
            Issue.record("the card lists its payments")
            return
        }
        #expect(items.map(\.id) == ["rent", "music"])
    }

    @Test("The year's figure leaves the salary out too")
    func yearly() throws {
        let card = try #require(regular([Self.salary, Self.rent], .year))
        #expect(card.metric.value == 1_800_000)
    }

    @Test("A repeating transfer to an own account and a stopped payment do not count")
    func transferAndStopped() throws {
        let saving = Self.series("saving", 50_000, "", to: "deposit")
        let stopped = Self.series("old", 9_000, "Fun", isActive: false)
        let card = try #require(regular([saving, stopped, Self.rent]))
        #expect(card.metric.value == 150_000)
    }

    @Test("Only a salary repeats: no card")
    func onlySalary() {
        #expect(regular([Self.salary]) == nil)
    }
}
