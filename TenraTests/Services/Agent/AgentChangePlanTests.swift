//
//  AgentChangePlanTests.swift
//  TenraTests
//
//  The category audit v2 and `propose_changes` (FinanceToolkit+ChangePlan,
//  docs/plans/2026-12-10-ten-full-agent.md §5.3): the audit names the categories that share
//  merchants; a plan becomes one draft whose operations run in a safe order, the person's
//  unticked changes are left out on Save, and changes that would step on each other are
//  refused. Amounts are KZT: no FX state is involved.
//

import Foundation
import Testing
@testable import Tenra

@MainActor
struct AgentChangePlanTests {

    private static let now = FastDateParser.date(from: "2026-10-28")!.addingTimeInterval(12 * 3600)

    /// What the fake writer was asked to save, in order.
    private final class Saved {
        var operations: [AgentDraftOperation] = []
    }

    /// Returns the store too: tests must retain it.
    private static func make() -> (FinanceToolkit, AgentDraftBook, TransactionStore, Saved) {
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        let repo = UserDefaultsRepository(userDefaults: defaults)
        let store = TransactionStore(
            repository: repo,
            balanceCoordinator: BalanceCoordinator(repository: repo),
            recurringStore: RecurringStore(repository: repo)
        )
        store.categories = [
            CustomCategory(id: "cat_cafe", name: "Кафе", colorHex: "#FF9500", type: .expense),
            CustomCategory(id: "cat_rest", name: "Рестораны", colorHex: "#FF3B30", type: .expense),
            CustomCategory(id: "cat_food", name: "Продукты", colorHex: "#34C759", type: .expense),
            CustomCategory(id: "cat_other", name: "Разное", colorHex: "#8E8E93", type: .expense),
            CustomCategory(id: "cat_gifts", name: "Подарки", colorHex: "#FF2D55", type: .expense),
            CustomCategory(id: "cat_salary", name: "Зарплата", colorHex: "#5856D6", type: .income),
        ]
        store.accounts = [Account(id: "acc_kaspi", name: "Kaspi Gold", currency: "KZT", balance: 260_850)]
        func tx(_ id: String, _ date: String, _ merchant: String, _ amount: Double, _ category: String) -> Transaction {
            Transaction(id: id, date: date, description: merchant, amount: amount, currency: "KZT", type: .expense, category: category, accountId: "acc_kaspi")
        }
        store.transactions = [
            tx("t_1", "2026-10-27", "Del Papa", 4_200, "Кафе"),
            tx("t_2", "2026-10-26", "Del Papa", 1_800, "Кафе"),
            tx("t_3", "2026-10-20", "Coffee Boom", 1_500, "Кафе"),
            tx("t_4", "2026-10-25", "Del Papa", 9_000, "Рестораны"),
            tx("t_5", "2026-10-24", "Magnum", 6_000, "Продукты"),
            tx("t_6", "2026-10-23", "Magnum", 3_000, "Разное"),
            tx("t_7", "2026-10-22", "Magnum", 2_000, "Разное"),
        ]
        let saved = Saved()
        let book = AgentDraftBook(writer: AgentDraftBook.Writer(
            save: { operation in
                saved.operations.append(operation)
                return .series("unused")
            },
            undo: { _ in }
        ))
        let toolkit = FinanceToolkit(store: store, drafts: book, learned: VoiceLearningStore(defaults: defaults), now: { now })
        return (toolkit, book, store, saved)
    }

    @Test func theAuditNamesCategoriesThatShareMerchants() async throws {
        let (toolkit, _, store, _) = Self.make()
        _ = store
        let output = await toolkit.execute(name: "get_category_audit", input: [:])
        let value = try #require(output.value, "\(output.error ?? "")")
        // Del Papa in Кафе and Рестораны (three records and one), Magnum in Продукты and Разное.
        #expect(value.value(atPath: "shared_merchants.0.category_ids.0") == "cat_cafe")
        #expect(value.value(atPath: "shared_merchants.0.category_ids.1") == "cat_rest")
        #expect(value.value(atPath: "shared_merchants.0.merchants.0") == "Del Papa")
        #expect(value.value(atPath: "shared_merchants.0.records") == 3)
        #expect(value.value(atPath: "shared_merchants.1.merchants.0") == "Magnum")
        // A merchant's share of its category's records.
        #expect(value.value(atPath: "categories.0.id") == "cat_rest")
        #expect(value.value(atPath: "categories.0.top_merchants.0.share_percent") == 100)
        #expect(value.value(atPath: "categories.1.merchants") == 2)
    }

    @Test func aPlanIsOneDraftThatRunsInASafeOrder() async throws {
        let (toolkit, book, store, saved) = Self.make()
        let output = await toolkit.execute(name: "propose_changes", input: [
            "changes": [
                ["action": "delete", "category": "cat_gifts", "reason": "Ни одной записи"],
                ["action": "merge", "category": "cat_rest", "into": "cat_cafe", "reason": "Те же места"],
                ["action": "move_merchant", "merchant": "Magnum", "into": "cat_food", "reason": "Это продукты"],
                ["action": "rename", "category": "cat_food", "name": "Еда домой", "reason": "Понятнее"],
            ],
        ])
        // Продукты takes Magnum's records and is renamed in the same plan: refused.
        #expect(output.value == nil)
        #expect(output.error?.contains("Change 4") == true)

        let plan = await toolkit.execute(name: "propose_changes", input: [
            "changes": [
                ["action": "delete", "category": "cat_gifts", "reason": "Ни одной записи"],
                ["action": "to_subcategory", "category": "cat_rest", "into": "cat_cafe", "reason": "Те же места"],
                ["action": "move_merchant", "merchant": "Magnum", "into": "cat_food", "reason": "Это продукты"],
            ],
        ])
        let value = try #require(plan.value, "\(plan.error ?? "")")
        let id = try #require(value["draft_id"]?.stringValue)
        let draft = try #require(book.drafts[id])
        let changes = try #require(draft.plan?.changes)
        // Merchants first, then the subcategory, then the deletion.
        #expect(changes.map(\.kind) == [.moveMerchant, .toSubcategory, .delete])
        #expect(changes[0].records == 2)
        #expect(changes[1].target == "Кафе|Рестораны")
        #expect(value.value(atPath: "changes.0.number") == 1)
        #expect(value.value(atPath: "changes.0.action") == "move_merchant")
        // Two edits, a merge and its tags, a deletion.
        #expect(draft.operations.count == 5)
        // Nothing changes before the tap.
        #expect(store.categories.count == 6)

        // The person unticks the deletion: Save writes the rest, in order.
        book.setIncluded(false, change: 3, in: id)
        #expect(book.drafts[id]?.plan?.includedCount == 2)
        await book.save(id)
        #expect(saved.operations.count == 4)
        guard case .transactionEdit = saved.operations.first, case .subcategoryTag = saved.operations.last else {
            Issue.record("expected the edits first and the tags last")
            return
        }
        #expect(!saved.operations.contains { if case .categoryDelete = $0 { true } else { false } })
        let after = try #require(book.drafts[id]?.plan)
        #expect(FinanceToolkit.unticked(after) == "the user unticked changes 3")
    }

    @Test func aPlanAddsDetailAsWellAsFolding() async throws {
        let (toolkit, book, store, _) = Self.make()
        let plan = await toolkit.execute(name: "propose_changes", input: [
            "changes": [
                ["action": "add_subcategory", "category": "cat_cafe", "name": "Рестораны", "merchants": ["Del Papa"], "reason": "Отдельно от кофе"],
                ["action": "new_category", "name": "Супермаркеты", "icon": "cart", "merchants": ["Magnum"], "reason": "Отдельно от рынка"],
            ],
        ])
        let value = try #require(plan.value, "\(plan.error ?? "")")
        let id = try #require(value["draft_id"]?.stringValue)
        let draft = try #require(book.drafts[id])
        let changes = try #require(draft.plan?.changes)
        // The new category comes first, then the subcategory.
        #expect(changes.map(\.kind) == [.newCategory, .addSubcategory])
        // Magnum outside the new category: one record in Продукты, two in Разное.
        #expect(changes[0].records == 3)
        #expect(changes[1].records == 2)
        guard case .categoryCreate(let created) = draft.operations.first else {
            Issue.record("expected the category to be created before its records move")
            return
        }
        #expect(created.name == "Супермаркеты")
        #expect(created.type == .expense)
        #expect(draft.operations.contains { if case .subcategoryTag(_, "Рестораны", let ids) = $0 { ids.count == 2 } else { false } })
        // Nothing changes before the tap.
        #expect(store.categories.count == 6)

        // A name the person already has, or a merchant two changes claim: refused.
        let twin = await toolkit.execute(name: "propose_changes", input: [
            "changes": [["action": "new_category", "name": "продукты", "merchants": ["Magnum"], "reason": "Еда"]],
        ])
        #expect(twin.value == nil)
        let clash = await toolkit.execute(name: "propose_changes", input: [
            "changes": [
                ["action": "add_subcategory", "category": "cat_food", "name": "Сети", "merchants": ["Magnum"], "reason": "Сети"],
                ["action": "move_merchant", "merchant": "Magnum", "into": "cat_food", "reason": "Это продукты"],
            ],
        ])
        #expect(clash.error?.contains("Change 2") == true)
    }

    @Test func aPlanRefusesWhatWouldLoseRecords() async throws {
        let (toolkit, _, store, _) = Self.make()
        _ = store
        let delete = await toolkit.execute(name: "propose_changes", input: [
            "changes": [["action": "delete", "category": "cat_other", "reason": "Свалка"]],
        ])
        #expect(delete.value == nil)
        let mixed = await toolkit.execute(name: "propose_changes", input: [
            "changes": [["action": "merge", "category": "cat_salary", "into": "cat_cafe", "reason": "Нет"]],
        ])
        #expect(mixed.value == nil)
        let noReason = await toolkit.execute(name: "propose_changes", input: [
            "changes": [["action": "merge", "category": "cat_rest", "into": "cat_cafe"]],
        ])
        #expect(noReason.value == nil)
    }
}
