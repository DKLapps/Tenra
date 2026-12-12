//
//  FinanceToolkit+ChangePlan.swift
//  Tenra
//
//  `propose_changes` (docs/plans/2026-12-10-ten-full-agent.md §5.2-5.3): the whole new order
//  of the categories on one card. The model sends the changes it would make after
//  `get_category_audit`, each with its reason: rename a category, fold it into another, make
//  it a subcategory of another, delete an unused one, move a merchant's records to another
//  category; and the other way, splitting what is too broad: a new subcategory for some of a
//  category's merchants, a new category for merchants that sit where they do not belong. The phone resolves each into the draft operations the single-change tools make
//  (`draft_category_change`, `draft_subcategory`, `draft_recategorize`), files them as one
//  draft with an `AgentChangePlan`, and the card lists the changes with a tick each. Save
//  writes the ticked ones in order, Undo takes them all back. Nothing changes before the tap.
//
//  The changes of one plan must not step on each other: a category changed by one change is
//  not touched by another, nor is it where another sends records. The operations run in an
//  order that keeps every check of the writers true: new categories and merchants move first,
//  then renames, merges and subcategories, then deletions.
//

import Foundation
import UIKit

extension FinanceToolkit {
    /// The most changes on one card.
    static let changePlanLimit = 20

    private struct ChangePlanInput: Decodable {
        struct Change: Decodable {
            let action: String
            let category: String?
            let into: String?
            let name: String?
            let merchant: String?
            let merchants: [String]?
            let icon: String?
            let reason: String?
        }

        let changes: [Change]
    }

    /// One change resolved: its operations and what the card and the model hear about it.
    private struct ResolvedChange {
        let kind: AgentChangePlan.Kind
        let subject: String
        let target: String?
        let records: Int
        let budgetLost: Bool
        let reason: String
        let operations: [AgentDraftOperation]
        let result: [String: JSONValue]

        /// The order the operations run in (see the header).
        var stage: Int {
            switch kind {
            case .newCategory, .moveMerchant: 0
            case .rename: 1
            case .merge, .toSubcategory, .addSubcategory: 2
            case .delete: 3
            }
        }
    }

    /// The colours a new category takes in turn (the onboarding presets').
    static let newCategoryColors = ["#22c55e", "#f97316", "#3b82f6", "#a855f7", "#ec4899", "#14b8a6", "#eab308", "#ef4444"]

    /// `propose_changes`: several changes to the categories as one draft, each with a tick.
    func proposeChanges(_ input: JSONValue) async throws -> AgentToolOutput {
        guard let drafts else { return .failure(Self.notYet("propose_changes")) }
        let args = try input.decoded(as: ChangePlanInput.self)
        guard !args.changes.isEmpty else { throw FinanceToolError(message: "changes is empty: give at least one change.") }
        guard args.changes.count <= Self.changePlanLimit else {
            throw FinanceToolError(message: "\(args.changes.count) changes: at most \(Self.changePlanLimit) on one card. Keep the most useful ones.")
        }

        var resolved: [ResolvedChange] = []
        // Categories a change alters, and the ones changes send records to.
        var changed: [String: Int] = [:]
        var targets: [String: Int] = [:]
        var newNames: [String: Int] = [:]
        var merchants: [String: Int] = [:]
        var subcategories: [String: Int] = [:]
        var moved = 0
        for (offset, change) in args.changes.enumerated() {
            let number = offset + 1
            func fail(_ message: String) -> FinanceToolError { FinanceToolError(message: "Change \(number): \(message)") }
            let reason = change.reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !reason.isEmpty, reason.count <= 160 else { throw fail("reason must be one line of 1 to 160 characters.") }
            func claim(_ category: CustomCategory) throws {
                if let other = changed[category.id] ?? targets[category.id] {
                    throw fail("\(category.name) is already in change \(other). One change per category; a category that takes records is not changed itself.")
                }
                changed[category.id] = number
            }
            func send(to category: CustomCategory) throws {
                if let other = changed[category.id] {
                    throw fail("\(category.name) is changed by change \(other): send the records to a category that stays as it is.")
                }
                targets[category.id] = targets[category.id] ?? number
            }

            switch change.action {
            case "rename":
                let subject = try category(change.category ?? "", field: "category")
                let name = change.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !name.isEmpty, name.count <= 40 else { throw fail("rename needs name, 1 to 40 characters.") }
                guard name != subject.name else { throw fail("\(subject.name) is already called that.") }
                if let twin = store.categories.first(where: { $0.id != subject.id && $0.type == subject.type && $0.name.lowercased() == name.lowercased() }) {
                    throw fail("A category called \(twin.name) exists (\(twin.id)). To join them use merge.")
                }
                let nameKey = "\(subject.type.rawValue)|\(name.lowercased())"
                if let other = newNames[nameKey] { throw fail("change \(other) gives the same name.") }
                try claim(subject)
                newNames[nameKey] = number
                resolved.append(ResolvedChange(
                    kind: .rename, subject: subject.name, target: name, records: recordCount(of: subject), budgetLost: false,
                    reason: reason, operations: [.categoryRename(before: subject, name: name)],
                    result: ["action": "rename", "category_id": .string(subject.id), "category": .string(subject.name), "name": .string(name)]
                ))

            case "merge", "to_subcategory":
                let subject = try category(change.category ?? "", field: "category")
                let into = try category(change.into ?? "", field: "into")
                guard into.id != subject.id else { throw fail("a category cannot go into itself.") }
                guard into.type == subject.type else {
                    throw fail("\(subject.name) and \(into.name) are of different types (expense and income).")
                }
                try claim(subject)
                try send(to: into)
                let records = recordCount(of: subject)
                let budgetLost = (subject.budgetAmount ?? 0) > 0
                var operations: [AgentDraftOperation] = [.categoryMerge(from: subject, into: into, records: records)]
                var result: [String: JSONValue] = [
                    "action": .string(change.action), "category_id": .string(subject.id), "category": .string(subject.name),
                    "into_id": .string(into.id), "into": .string(into.name), "records": .number(Double(records)),
                    "budget_lost": .bool(budgetLost),
                ]
                let kind: AgentChangePlan.Kind = change.action == "merge" ? .merge : .toSubcategory
                var target = into.name
                if kind == .toSubcategory {
                    // Its records keep its name as a subcategory of the other category.
                    let name = change.name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? subject.name
                    guard name.count <= 40 else { throw fail("name must be 40 characters or fewer.") }
                    let ids = store.transactions.compactMap { tx in
                        tx.category == subject.name && tx.type != .internalTransfer && tx.type.categoryPickerSourceType == subject.type ? tx.id : nil
                    }
                    operations.append(.subcategoryTag(category: into, name: name, transactionIds: ids))
                    result["subcategory"] = .string(name)
                    target = "\(into.name)|\(name)"
                }
                resolved.append(ResolvedChange(
                    kind: kind, subject: subject.name, target: target, records: records, budgetLost: budgetLost,
                    reason: reason, operations: operations, result: result
                ))

            case "delete":
                let subject = try category(change.category ?? "", field: "category")
                let records = recordCount(of: subject)
                guard records == 0 else {
                    throw fail("\(subject.name) has \(records) records: it cannot be deleted. Use merge, which keeps them.")
                }
                guard !store.recurringSeries.contains(where: { $0.category == subject.name }) else {
                    throw fail("a subscription or a regular payment uses \(subject.name): use merge instead.")
                }
                try claim(subject)
                let budgetLost = (subject.budgetAmount ?? 0) > 0
                resolved.append(ResolvedChange(
                    kind: .delete, subject: subject.name, target: nil, records: 0, budgetLost: budgetLost,
                    reason: reason, operations: [.categoryDelete(subject)],
                    result: ["action": "delete", "category_id": .string(subject.id), "category": .string(subject.name), "budget_lost": .bool(budgetLost)]
                ))

            case "move_merchant":
                let merchant = change.merchant?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let needle = merchant.lowercased()
                guard needle.count >= 2 else { throw fail("move_merchant needs merchant, at least two characters of its name.") }
                if let other = merchants[needle] { throw fail("change \(other) moves \(merchant) already.") }
                let target = try category(change.into ?? "", field: "into")
                try send(to: target)
                let found = await merchantRecords(needle, outside: target)
                guard !found.isEmpty else {
                    throw fail("no \(target.type.rawValue) record of \(merchant) sits outside \(target.name). Check the name in get_category_audit's top_merchants.")
                }
                moved += found.count
                guard moved <= Self.recategorizeLimit else {
                    throw fail("the merchants of this card move \(moved) records: at most \(Self.recategorizeLimit) on one card. Keep the merchants with the most records, or propose the rest later.")
                }
                merchants[needle] = number
                let from = Set(found.map(\.category)).sorted()
                resolved.append(ResolvedChange(
                    kind: .moveMerchant, subject: merchant, target: target.name, records: found.count, budgetLost: false,
                    reason: reason,
                    operations: found.map { .transactionEdit(AgentTransactionEdit(before: $0, after: Self.moved($0, to: target.name))) },
                    result: [
                        "action": "move_merchant", "merchant": .string(merchant), "into_id": .string(target.id), "into": .string(target.name),
                        "records": .number(Double(found.count)), "from_categories": .array(from.map(JSONValue.string)),
                    ]
                ))

            case "add_subcategory":
                let subject = try category(change.category ?? "", field: "category")
                let name = change.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !name.isEmpty, name.count <= 40 else { throw fail("add_subcategory needs name, 1 to 40 characters.") }
                let needles = (change.merchants ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { $0.count >= 2 }
                guard !needles.isEmpty else { throw fail("add_subcategory needs merchants: the names whose records get the subcategory.") }
                let key = "\(subject.id)|\(name.lowercased())"
                if let other = subcategories[key] { throw fail("change \(other) makes the same subcategory.") }
                for needle in needles {
                    if let other = merchants[needle] { throw fail("change \(other) takes \(needle) already.") }
                }
                try send(to: subject)
                let ids = store.transactions.compactMap { tx -> String? in
                    guard tx.category == subject.name, tx.type != .internalTransfer, tx.type.categoryPickerSourceType == subject.type else { return nil }
                    let merchant = tx.description.lowercased()
                    return needles.contains(where: { merchant.contains($0) }) ? tx.id : nil
                }
                guard !ids.isEmpty else {
                    throw fail("no record of \(subject.name) names those merchants. Use names from its top_merchants.")
                }
                subcategories[key] = number
                for needle in needles { merchants[needle] = number }
                resolved.append(ResolvedChange(
                    kind: .addSubcategory, subject: subject.name, target: name, records: ids.count, budgetLost: false,
                    reason: reason, operations: [.subcategoryTag(category: subject, name: name, transactionIds: ids)],
                    result: [
                        "action": "add_subcategory", "category_id": .string(subject.id), "category": .string(subject.name),
                        "subcategory": .string(name), "records": .number(Double(ids.count)),
                    ]
                ))

            case "new_category":
                let name = change.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !name.isEmpty, name.count <= 40 else { throw fail("new_category needs name, 1 to 40 characters.") }
                if let twin = store.categories.first(where: { $0.type == .expense && $0.name.lowercased() == name.lowercased() }) {
                    throw fail("a category called \(twin.name) exists (\(twin.id)): move the merchants there with move_merchant.")
                }
                let nameKey = "\(TransactionType.expense.rawValue)|\(name.lowercased())"
                if let other = newNames[nameKey] { throw fail("change \(other) gives the same name.") }
                let needles = (change.merchants ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 2 }
                guard !needles.isEmpty else { throw fail("new_category needs merchants: the names whose records move into it.") }
                let symbol = change.icon.flatMap { UIImage(systemName: $0) != nil ? $0 : nil } ?? "square.grid.2x2" // design-lint:ignore checks that the model's icon is a real Apple symbol name; nothing is drawn
                let created = CustomCategory(
                    name: name,
                    iconSource: .sfSymbol(symbol),
                    colorHex: Self.newCategoryColors[store.categories.count % Self.newCategoryColors.count],
                    type: .expense
                )
                var edits: [AgentDraftOperation] = []
                for merchant in needles {
                    let needle = merchant.lowercased()
                    if let other = merchants[needle] { throw fail("change \(other) moves \(merchant) already.") }
                    let found = await merchantRecords(needle, outside: created)
                    guard !found.isEmpty else { throw fail("no expense record names \(merchant). Use names from get_category_audit's top_merchants.") }
                    merchants[needle] = number
                    edits += found.map { .transactionEdit(AgentTransactionEdit(before: $0, after: Self.moved($0, to: name))) }
                }
                moved += edits.count
                guard moved <= Self.recategorizeLimit else {
                    throw fail("the merchants of this card move \(moved) records: at most \(Self.recategorizeLimit) on one card. Keep the merchants with the most records, or propose the rest later.")
                }
                newNames[nameKey] = number
                resolved.append(ResolvedChange(
                    kind: .newCategory, subject: name, target: nil, records: edits.count, budgetLost: false,
                    reason: reason, operations: [.categoryCreate(created)] + edits,
                    result: [
                        "action": "new_category", "category": .string(name), "icon": .string(symbol),
                        "merchants": .array(needles.map(JSONValue.string)), "records": .number(Double(edits.count)),
                    ]
                ))

            default:
                throw fail("unknown action \(change.action). Use rename, merge, to_subcategory, delete, move_merchant, add_subcategory or new_category.")
            }
        }

        // A category whose records all move to other categories by merchant is still changed
        // by its own change only: the checks above already keep the two apart.
        let ordered = resolved.enumerated().sorted { ($0.element.stage, $0.offset) < ($1.element.stage, $1.offset) }
        var operations: [AgentDraftOperation] = []
        var changes: [AgentChangePlan.Change] = []
        var described: [JSONValue] = []
        for (index, (_, change)) in ordered.enumerated() {
            let start = operations.count
            operations.append(contentsOf: change.operations)
            let number = index + 1
            changes.append(AgentChangePlan.Change(
                id: number, kind: change.kind, subject: change.subject, target: change.target, records: change.records,
                budgetLost: change.budgetLost, reason: change.reason, operations: start..<operations.count
            ))
            var entry = change.result
            entry["number"] = .number(Double(number))
            described.append(.object(entry))
        }
        let id = drafts.add(operations, plan: AgentChangePlan(changes: changes))
        return .success([
            "draft_id": .string(id),
            "changes": .array(described),
            "saved": false,
        ])
    }

    /// Every income or expense of the merchant outside the category, of its type, as
    /// `draft_recategorize` finds them; swept off the main actor.
    private func merchantRecords(_ needle: String, outside target: CustomCategory) async -> [Transaction] {
        let all = store.transactions
        let special = Set(store.accounts.filter { $0.isLoan || $0.isDeposit }.map(\.id))
        let type = target.type
        let name = target.name
        let today = FastDateParser.string(from: now())
        return await Task.detached(priority: .userInitiated) {
            all.filter { transaction in
                transaction.type == type && transaction.category != name && transaction.date <= today
                    && !(transaction.accountId.map(special.contains) ?? false)
                    && transaction.description.lowercased().contains(needle)
            }
        }.value
    }

    /// What a plan draft holds, for `<draft_status>`: the changes the person unticked.
    static func unticked(_ plan: AgentChangePlan) -> String? {
        guard !plan.excluded.isEmpty else { return nil }
        return "the user unticked changes " + plan.excluded.sorted().map(String.init).joined(separator: ", ")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
