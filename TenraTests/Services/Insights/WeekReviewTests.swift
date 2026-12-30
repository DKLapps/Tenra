//
//  WeekReviewTests.swift
//  TenraTests
//
//  "The week in review" (WeekReview, WeekReviewAnswers) and the one-off mark it puts on a purchase,
//  on the plan's own example: Magnum takes about 7 300 ₸ a visit, and on 11 December it took 28 600 ₸.
//

import CoreData
import Foundation
import Testing
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct WeekReviewTests {

    init() {
        CurrencyRateStore.shared.clearAll()
    }

    /// Weeks from Monday: 14 December 2026 is one.
    private static let calendar: Calendar = {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }()

    private static func date(_ text: String) -> Date { FastDateParser.date(from: text)! }

    private static func tx(
        _ day: String, _ amount: Double, _ description: String, _ category: String = "Groceries",
        series: String? = nil, isOneOff: Bool = false
    ) -> Transaction {
        Transaction(
            id: "\(day)-\(description)", date: day, description: description, amount: amount, currency: "KZT",
            type: .expense, category: category, accountId: "a", recurringSeriesId: series,
            createdAt: date(day).timeIntervalSince1970, isOneOff: isOneOff
        )
    }

    private static let bigShop = tx("2026-12-11", 28_600, "Magnum")
    /// Magnum about every four days, and 2 000 ₸ of coffee a day since 1 November.
    private static let life: [Transaction] = {
        var rows = [
            tx("2026-11-24", 6_900, "Magnum"), tx("2026-11-28", 7_400, "Magnum"),
            tx("2026-12-02", 7_200, "Magnum"), tx("2026-12-07", 7_300, "Magnum"),
        ]
        var day = date("2026-11-01")
        while day <= date("2026-12-16") {
            rows.append(tx(FastDateParser.string(from: day), 2_000, "Coffee Boom", "Cafe"))
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return rows
    }()

    private static func review(
        _ rows: [Transaction], on day: String = "2026-12-16", often: [String: Double] = [:]
    ) -> WeekReview? {
        WeekReview.make(
            transactions: rows, baseCurrency: "KZT", rates: RateSnapshot(), often: often, now: date(day), calendar: calendar
        )
    }

    private static func pace(_ rows: [Transaction]) -> Double {
        InsightsService.everydayPace(transactions: rows, baseCurrency: "KZT", rates: RateSnapshot(), now: date("2026-12-16"))!
    }

    // MARK: - Questions

    @Test("The large shop is asked about, against what a visit usually takes")
    func largeShop() throws {
        let review = try #require(Self.review(Self.life + [Self.bigShop]))
        #expect(review.week == "2026-12-07")
        #expect(review.questions.count == 1)
        let question = try #require(review.questions.first)
        #expect(question.name == "Magnum")
        #expect(question.basis == .merchant)
        #expect(question.amount == 28_600)
        #expect(question.usual == 7_200)
        #expect(question.visits.map(\.amount) == [6_900, 7_400, 7_200, 7_300, 28_600])
    }

    @Test("An ordinary week asks nothing, and nothing is asked later in the week")
    func nothingToAsk() {
        #expect(Self.review(Self.life) == nil)
        let rows = Self.life + [Self.bigShop]
        #expect(Self.review(rows, on: "2026-12-14") != nil)
        #expect(Self.review(rows, on: "2026-12-17") == nil)
        // Its week is over by then.
        #expect(Self.review(rows, on: "2026-12-21") == nil)
    }

    @Test("A place met for the first time is compared with its category, then with everything")
    func firstVisit() throws {
        let tools = Self.tx("2026-12-10", 60_000, "Leroy Merlin", "Home")
        let overall = try #require(Self.review(Self.life + [tools])?.questions.first)
        #expect(overall.basis == .all)
        #expect(overall.visits.isEmpty)
        let home = ["2026-11-05", "2026-11-15", "2026-11-25"].map { Self.tx($0, 9_000, "Shop \($0)", "Home") }
        let inCategory = try #require(Self.review(Self.life + home + [tools])?.questions.first)
        #expect(inCategory.basis == .category)
        #expect(inCategory.usual == 9_000)
        #expect(inCategory.visits.count == 4)
    }

    @Test("Payments that repeat, small differences and marked purchases are not asked about")
    func left() {
        #expect(Self.review(Self.life + [Self.tx("2026-12-10", 150_000, "Rent", "Home", series: "rent")]) == nil)
        #expect(Self.review(Self.life + [Self.tx("2026-12-10", 4_100, "Coffee Boom", "Cafe")]) == nil)
        #expect(Self.review(Self.life + [Self.bigShop.withOneOff(true)]) == nil)
    }

    @Test("It happens often: asked again only above that amount")
    func often() throws {
        let rows = Self.life + [Self.bigShop]
        let key = try #require(Self.review(rows)?.questions.first?.key)
        #expect(Self.review(rows, often: [key: 28_600]) == nil)
        #expect(Self.review(rows, often: [key: 20_000]) != nil)
    }

    // MARK: - The mark

    @Test("One-off takes the purchase out of the usual day; taking it back returns it")
    func changesForecasts() {
        let rows = Self.life + [Self.bigShop]
        let before = Self.pace(rows)
        let marked = rows.map { $0.id == Self.bigShop.id ? $0.withOneOff(true) : $0 }
        // The last 30 days hold all five visits.
        #expect(abs(before - Self.pace(marked) - 28_600.0 / 30) < 0.01)
        #expect(Self.pace(marked) == Self.pace(Self.life))
        #expect(Self.pace(marked.map { $0.withOneOff(false) }) == before)
    }

    @Test("A one-off is spent from the limit, and the limit's forecast is not made of it")
    func limits() {
        let category = CustomCategory(id: "g", name: "Groceries", colorHex: "#22c55e", type: .expense, budgetAmount: 60_000)
        let shop = Self.tx("2026-12-11", 14_000, "Magnum")
        let rows = Self.life + [Self.tx("2026-12-04", 3_000, "Small"), Self.tx("2026-12-09", 3_000, "Small"), Self.tx("2026-12-13", 3_000, "Small")]
        func projected(_ shop: Transaction) -> Double {
            CategoryBudgetService.projectedSpent(
                for: category, spent: 37_500, transactions: rows + [shop], baseCurrency: "KZT",
                rates: RateSnapshot(), now: Self.date("2026-12-16")
            )
        }
        #expect(projected(shop.withOneOff(true)) < projected(shop))
        #expect(projected(shop.withOneOff(true)) > 37_500)
    }

    // MARK: - Answers

    @Test("Answered questions do not come back this week; a new week starts over")
    func answers() throws {
        let defaults = UserDefaults(suiteName: "WeekReviewTests")!
        defaults.removePersistentDomain(forName: "WeekReviewTests")
        let shops = (0..<6).map { Self.tx("2026-12-1\($0 % 3)", 60_000 + Double($0) * 1_000, "Store \($0) \(["a", "b", "c", "d", "e", "f"][$0])", "Home") }
        let found = Self.review(Self.life + shops)
        let review = try #require(found)
        #expect(review.questions.count > WeekReview.limit)
        let answers = WeekReviewAnswers(defaults: defaults)
        let first = answers.remaining(of: review)
        #expect(first.count == WeekReview.limit)
        answers.answer(first[0], week: review.week, often: true)
        let kept = WeekReviewAnswers(defaults: defaults)
        #expect(kept.remaining(of: review).count == WeekReview.limit - 1)
        #expect(!kept.remaining(of: review).contains(first[0]))
        #expect(kept.often[first[0].key] == first[0].amount)
        #expect(kept.remaining(of: review, besides: ["Home"]).isEmpty)
        let nextWeek = WeekReview(week: "2026-12-14", questions: review.questions)
        #expect(kept.remaining(of: nextWeek).count == WeekReview.limit)
        kept.clear()
        #expect(kept.remaining(of: review).count == WeekReview.limit)
    }

    // MARK: - Kept

    @Test("The mark is kept in JSON, and a transaction without one reads as ordinary")
    func json() throws {
        let marked = Self.bigShop.withOneOff(true)
        #expect(try JSONDecoder().decode(Transaction.self, from: JSONEncoder().encode(marked)).isOneOff)
        let plain = try JSONEncoder().encode(Self.bigShop)
        #expect(!String(decoding: plain, as: UTF8.self).contains("isOneOff"))
        #expect(try !JSONDecoder().decode(Transaction.self, from: plain).isOneOff)
        #expect(marked.withCategory("Home").isOneOff)
        #expect(marked.renamingCategory(to: "Food").isOneOff)
    }

    // The store itself: not in the lab.
    /// v20 added the mark (`TransactionEntity.isOneOff`): a v19 store (a backup made before) opens,
    /// its purchase is not marked, and a mark set after that is read back from the file.
    @Test func aV19StoreOpensAndKeepsTheMark() throws {
        let momd = try #require(Bundle.main.url(forResource: "Tenra", withExtension: "momd"))
        let v19 = try #require(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("Tenra v19.mom")))
        let current = try #require(NSManagedObjectModel(contentsOf: momd))
        #expect(v19.entitiesByName["TransactionEntity"]?.attributesByName["isOneOff"] == nil)
        #expect((try? NSMappingModel.inferredMappingModel(forSourceModel: v19, destinationModel: current)) != nil)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OneOffMigration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Tenra.sqlite")

        let oldCoordinator = NSPersistentStoreCoordinator(managedObjectModel: v19)
        let oldStore = try oldCoordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url, options: nil)
        let oldContext = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        oldContext.persistentStoreCoordinator = oldCoordinator
        let entity = try #require(v19.entitiesByName["TransactionEntity"])
        try oldContext.performAndWait {
            let shop = NSManagedObject(entity: entity, insertInto: oldContext)
            shop.setValue("shop", forKey: "id")
            shop.setValue(28_600.0, forKey: "amount")
            try oldContext.save()
        }
        try oldCoordinator.remove(oldStore)

        for isMarked in [false, true] {
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: current)
            let store = try coordinator.addPersistentStore(
                ofType: NSSQLiteStoreType, configurationName: nil, at: url,
                options: [NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true]
            )
            let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            context.persistentStoreCoordinator = coordinator
            try context.performAndWait {
                let shop = try #require(try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "TransactionEntity")).first)
                #expect(shop.value(forKey: "amount") as? Double == 28_600)
                #expect(shop.value(forKey: "isOneOff") as? Bool == isMarked)
                shop.setValue(true, forKey: "isOneOff")
                try context.save()
            }
            try coordinator.remove(store)
        }
    }
}
