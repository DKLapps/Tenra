//
//  CountedMoneyEverywhereTests.swift
//  TenraTests
//
//  An account outside the total balance is outside the limits and the categories too (owner's
//  decision, 2026-12-30): a category has one amount on Home, in Categories, on its own and its
//  merchant's screen, in Analytics' budgets, in the widget and in Ten's answers, and turning the
//  account's toggle moves them all.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct CountedMoneyEverywhereTests {

    private static let card = Account(id: "card", name: "Kaspi Gold", currency: "KZT", initialBalance: 500_000, balance: 500_000)
    private static let shared = Account(
        id: "shared", name: "Shared", currency: "KZT", initialBalance: 900_000, balance: 900_000, includeInBalance: false
    )
    private static let food = CustomCategory(
        id: "food", name: "Food", iconSource: .sfSymbol("cart"), colorHex: "#22c55e", type: .expense,
        budgetAmount: 150_000, budgetPeriod: .monthly, budgetResetDay: 1
    )

    private static func today(_ id: String, _ amount: Double, account: String) -> Transaction {
        Transaction(
            id: id, date: FastDateParser.string(from: Date()), description: "Magnum", amount: amount, currency: "KZT",
            type: .expense, category: "Food", accountId: account
        )
    }

    // MARK: - One amount

    /// 12 000 from the card and 70 000 from the shared account, today.
    private static func app() async throws -> AppCoordinator {
        let repository = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: "counted.\(UUID().uuidString)")!)
        let app = AppCoordinator(repository: repository)
        await app.initialize()
        let store = app.transactionStore
        store.updateBaseCurrency("KZT")
        store.addAccount(card)
        store.addAccount(shared)
        store.addCategory(food)
        _ = try await store.add(today("mine", 12_000, account: "card"))
        _ = try await store.add(today("theirs", 70_000, account: "shared"))
        return app
    }

    /// The category's amount this month wherever it is shown, by place.
    private static func amounts(_ app: AppCoordinator) async throws -> [String: Double] {
        let store = app.transactionStore
        let month = try #require(Calendar.current.dateInterval(of: .month, for: Date()))
        let counted = CountedMoney(accounts: store.accounts)
        let toolkit = FinanceToolkit(store: store, now: { Date() })
        let budgets = await toolkit.execute(name: "get_budgets", input: [:])
        let summary = await toolkit.execute(name: "get_spending_summary", input: [
            "from": .string(FastDateParser.string(from: month.start)), "to": .string(FastDateParser.string(from: Date())),
            "type": "expense", "category_ids": ["food"],
        ])
        func number(_ value: JSONValue?) -> Double {
            guard case .number(let number)? = value else { return .nan }
            return number
        }
        return [
            "Home": TransactionCategoryPickerCoordinator.computeCategoryExpenses(
                transactions: counted.transactions(store.transactions), filterStart: month.start, filterEnd: month.end,
                baseCurrency: "KZT", validCategoryNames: ["Food"], rates: RateSnapshot()
            )["Food"]?.total ?? 0,
            "limit": CategoryBudgetService(store: store).budgetProgress(for: food)?.spent ?? .nan,
            "limit by day": CategoryBudgetService(store: store).budgetPace(for: food)?.spentByDay.last ?? .nan,
            "category": CategoryAggregatesCalculator.compute(
                categoryName: "Food", periodStart: month.start, periodEnd: month.end, baseCurrency: "KZT", store: store
            ).amountInPeriod,
            "merchant": MerchantHistory.summary(
                of: MerchantGroupStore.Selection(merchants: ["magnum"], links: [:]), in: store.transactions, money: counted,
                periodStart: month.start, periodEnd: month.end, baseCurrency: "KZT"
            ).spentInPeriod,
            "Analytics": CategoryBudgetService.budgetProgress(
                for: food, transactions: counted.transactions(store.transactions), baseCurrency: "KZT"
            )?.spent ?? .nan,
            // Everything here was spent today.
            "widget": await WidgetSnapshotBuilder.build(coordinator: app).spentToday,
            "Ten, limits": number(budgets.value?.value(atPath: "budgets.0.spent")),
            "Ten, spending": number(summary.value?["total"]),
        ]
    }

    private static func expect(_ app: AppCoordinator, _ amount: Double, _ comment: Comment) async throws {
        for (place, value) in try await amounts(app) {
            #expect(value == amount, "\(place), \(comment)")
        }
    }

    /// Waits for the totals to follow the accounts (the rebuild runs off the main actor).
    private static func settle(_ store: TransactionStore) async throws {
        for _ in 0..<500 where store.categoryAggregatesCounted != CountedMoney(accounts: store.accounts) {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.categoryAggregatesCounted == CountedMoney(accounts: store.accounts))
    }

    @Test("A category has one amount everywhere, and the account's toggle moves it everywhere")
    func oneAmount() async throws {
        let app = try await Self.app()
        let store = app.transactionStore
        try await Self.settle(store)
        try await Self.expect(app, 12_000, "the shared account left out")

        var shared = Self.shared
        shared.includeInBalance = true
        store.updateAccount(shared)
        try await Self.settle(store)
        try await Self.expect(app, 82_000, "the shared account back in the balance")

        shared.includeInBalance = false
        store.updateAccount(shared)
        try await Self.settle(store)
        try await Self.expect(app, 12_000, "left out again")
        // The history keeps every row.
        #expect(store.transactionsByCategoryName["Food"]?.count == 2)
    }

    // MARK: - The totals row by row

    private static func store() -> TransactionStore {
        let repository = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: "counted.\(UUID().uuidString)")!)
        let store = TransactionStore(
            repository: repository, balanceCoordinator: BalanceCoordinator(repository: repository),
            recurringStore: RecurringStore(repository: repository)
        )
        store.categories = [food]
        store.rebuildCategoryLookups()
        store.accounts = [card, shared]
        store.rebuildAccountById()
        store.hasCompletedInitialLoad = true
        return store
    }

    private static func spent(_ store: TransactionStore) -> Double {
        CategoryBudgetService(store: store).calculateSpent(for: food, store: store)
    }

    @Test("A row moved to the other account, edited or removed there")
    func rows() async throws {
        let store = Self.store()
        _ = try await store.add(Self.today("a", 12_000, account: "card"))
        let b = try await store.add(Self.today("b", 70_000, account: "shared"))
        #expect(Self.spent(store) == 12_000)

        // The amount and the category stay, only the account changes.
        try await store.update(Self.today("b", 70_000, account: "card"))
        #expect(Self.spent(store) == 82_000)
        try await store.update(Self.today("b", 70_000, account: "shared"))
        #expect(Self.spent(store) == 12_000)
        try await store.update(Self.today("b", 90_000, account: "shared"))
        #expect(Self.spent(store) == 12_000)

        try await store.delete(b)
        #expect(Self.spent(store) == 12_000)
        store.rebuildCategoryIndexes()
        #expect(Self.spent(store) == 12_000)
    }

    @Test("A row removed before the rebuild lands takes out what was put in")
    func removedMidway() async throws {
        let store = Self.store()
        _ = try await store.add(Self.today("a", 12_000, account: "card"))
        let b = try await store.add(Self.today("b", 70_000, account: "shared"))
        var shared = Self.shared
        shared.includeInBalance = true
        store.updateAccount(shared)
        try await store.delete(b)
        try await Self.settle(store)
        #expect(Self.spent(store) == 12_000)
    }

    @Test("The rows of a deleted account count again, as on Home")
    func deletedAccount() async throws {
        let store = Self.store()
        _ = try await store.add(Self.today("b", 70_000, account: "shared"))
        #expect(Self.spent(store) == 0)
        store.deleteAccount("shared")
        try await Self.settle(store)
        #expect(Self.spent(store) == 70_000)
    }

    // MARK: - The load

    @Test("A table saved by a version that counted every account is rebuilt")
    func savedTable() {
        let rows = [Self.today("a", 12_000, account: "card"), Self.today("b", 70_000, account: "shared")]
        let dates = [rows[0].date: FastDateParser.date(from: rows[0].date)!]
        let counted = CountedMoney(accounts: [Self.card, Self.shared])
        func table(_ counted: CountedMoney) -> [CategoryAggregate] {
            Array(TransactionStore.computeCategoryAggregates(
                transactions: rows, counted: counted, parsedDates: dates, baseCurrency: "KZT"
            ).aggregates.values)
        }
        let old = table(CountedMoney(accounts: []))
        #expect(!TransactionStore.persistedCategoryAggregatesMatch(old, transactions: rows, counted: counted, parsedDates: dates))
        #expect(TransactionStore.persistedCategoryAggregatesMatch(table(counted), transactions: rows, counted: counted, parsedDates: dates))
        #expect(table(counted).allSatisfy { $0.expenseAmount == 12_000 })
    }

    // MARK: - Merchant and Ten's advice

    @Test("A merchant's screen lists every operation and counts the money in the balance")
    func merchant() {
        let month = Calendar.current.dateInterval(of: .month, for: Date())!
        let summary = MerchantHistory.summary(
            of: MerchantGroupStore.Selection(merchants: ["magnum"], links: [:]),
            in: [Self.today("a", 12_000, account: "card"), Self.today("b", 70_000, account: "shared")],
            money: CountedMoney(accounts: [Self.card, Self.shared]),
            periodStart: month.start, periodEnd: month.end, baseCurrency: "KZT"
        )
        #expect(summary.transactions.count == 2)
        #expect(summary.spentThisMonth == 12_000)
        #expect(summary.spentThisYear == 12_000)
        #expect(summary.visitsInPeriod == 1)
    }

    @Test("Ten suggests a limit from the money the limit counts")
    func suggestedLimit() {
        let lastMonth = FastDateParser.string(from: Calendar.current.date(byAdding: .month, value: -1, to: Date())!)
        func row(_ id: String, _ amount: Double, _ account: String) -> Transaction {
            Transaction(
                id: id, date: lastMonth, description: "Magnum", amount: amount, currency: "KZT", type: .expense,
                category: "Food", accountId: account
            )
        }
        let store = Self.store()
        store.transactions = [row("a", 30_000, "card"), row("b", 90_000, "shared")]
        let snapshot = FinanceToolkit(store: store, now: { Date() }).makeSnapshot()
        let answer = FinanceToolkitCompute.budgetSuggestions(
            snapshot, categories: [.init(id: "food", name: "Food", monthlyLimit: 150_000, hasOtherPeriod: false)]
        )
        #expect(answer.value(atPath: "categories.0.highest") == .number(30_000))
    }
}
