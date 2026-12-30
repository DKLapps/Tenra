//
//  FinanceToolkitCompute+CategoryAudit.swift
//  Tenra
//
//  `get_category_audit` (docs/plan-ten-agent.md, order in the data): how the person's
//  categories and subcategories are used over the last twelve months, for the assistant to
//  suggest a tidier set. Per category: records and their total in the base currency, its share
//  of its type, the last record, the merchants that fill it with their share of its records,
//  its subcategories with their use and the records left without one; apart, the pairs of
//  categories of one type that share merchants (the ones that mean the same), and the records
//  whose category no longer exists. A sweep over the history, run off the main actor on the
//  read tools' snapshot. Nothing is written: the changes go through `propose_changes` (one card
//  for the whole new order, docs/plans/2026-12-10-ten-full-agent.md §5.3),
//  `draft_category_change` and `draft_recategorize`.
//

import Foundation

extension FinanceToolkitCompute {
    nonisolated struct AuditCategory: Sendable {
        nonisolated struct Sub: Sendable {
            let id: String
            let name: String
        }

        let id: String
        let name: String
        let isIncome: Bool
        let hasBudget: Bool
        let subcategories: [Sub]
    }

    /// The most merchants one category lists.
    nonisolated static let auditMerchantLimit = 8
    /// The most pairs of categories with shared merchants, and merchants named per pair.
    nonisolated static let auditPairLimit = 10
    nonisolated static let auditPairMerchantLimit = 5

    private nonisolated struct AuditTally {
        var records = 0
        var total = 0.0
        var recordsAllTime = 0
        var lastDate: String?
        var merchants: [String: Int] = [:]
        var withoutSubcategory = 0
        var bySubcategory: [String: Int] = [:]
    }

    /// - Parameter subcategoryIdsByTransaction: the subcategories each record is tagged with.
    nonisolated static func categoryAudit(
        _ s: FinanceSnapshot,
        categories: [AuditCategory],
        subcategoryIdsByTransaction: [String: [String]],
        calendar: Calendar = .current
    ) -> JSONValue {
        let from = calendar.date(byAdding: .month, value: -12, to: s.now).map(FastDateParser.string(from:)) ?? s.today
        let rates = RateSnapshot()
        // A name may be used by an expense and an income category: the type tells them apart.
        func key(_ name: String, income: Bool) -> String { "\(income ? "i" : "e")|\(name)" }
        let known = Set(categories.map { key($0.name, income: $0.isIncome) })

        var tallies: [String: AuditTally] = [:]
        var lostRecords = 0
        var lostTotal = 0.0
        var typeTotals: [Bool: Double] = [:]
        for tx in s.transactions where (tx.type == .expense || tx.type == .income) && tx.date <= s.today {
            let income = tx.type == .income
            let id = key(tx.category, income: income)
            let inPeriod = tx.date >= from
            guard known.contains(id) else {
                if inPeriod {
                    lostRecords += 1
                    if !s.counted.isExcluded(tx) { lostTotal += baseAmount(tx, base: s.baseCurrency, rates: rates) }
                }
                continue
            }
            var tally = tallies[id] ?? AuditTally()
            tally.recordsAllTime += 1
            if tally.lastDate.map({ tx.date > $0 }) ?? true { tally.lastDate = tx.date }
            if inPeriod {
                // Every record is counted; the money is that of the accounts in the total balance.
                let amount = s.counted.isExcluded(tx) ? 0 : baseAmount(tx, base: s.baseCurrency, rates: rates)
                tally.records += 1
                tally.total += amount
                typeTotals[income, default: 0] += amount
                let merchant = tx.description.trimmingCharacters(in: .whitespacesAndNewlines)
                if !merchant.isEmpty { tally.merchants[merchant, default: 0] += 1 }
                let tags = subcategoryIdsByTransaction[tx.id] ?? []
                if tags.isEmpty { tally.withoutSubcategory += 1 }
                for tag in tags { tally.bySubcategory[tag, default: 0] += 1 }
            }
            tallies[id] = tally
        }

        let rows: [(total: Double, name: String, value: JSONValue)] = categories.map { category in
            let tally = tallies[key(category.name, income: category.isIncome)] ?? AuditTally()
            let typeTotal = typeTotals[category.isIncome] ?? 0
            let merchants = tally.merchants
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(auditMerchantLimit)
                .map { merchant in
                    JSONValue.object([
                        "name": .string(merchant.key),
                        "records": .number(Double(merchant.value)),
                        "share_percent": .number(tally.records > 0 ? (Double(merchant.value) / Double(tally.records) * 1000).rounded() / 10 : 0),
                    ])
                }
            let subcategories = category.subcategories.map { sub in
                JSONValue.object(["id": .string(sub.id), "name": .string(sub.name), "records": .number(Double(tally.bySubcategory[sub.id] ?? 0))])
            }
            let value: JSONValue = [
                "id": .string(category.id),
                "name": .string(category.name),
                "type": .string(category.isIncome ? "income" : "expense"),
                "records": .number(Double(tally.records)),
                "total": .number(round2(tally.total)),
                "share_percent": .number(typeTotal > 0 ? (tally.total / typeTotal * 1000).rounded() / 10 : 0),
                "last_date": tally.lastDate.map(JSONValue.string) ?? .null,
                // Never used at all, and used before but not in these twelve months.
                "unused": .bool(tally.recordsAllTime == 0),
                "idle": .bool(tally.recordsAllTime > 0 && tally.records == 0),
                "has_budget": .bool(category.hasBudget),
                "merchants": .number(Double(tally.merchants.count)),
                "top_merchants": .array(Array(merchants)),
                "subcategories": .array(subcategories),
                "without_subcategory": .number(Double(category.subcategories.isEmpty ? 0 : tally.withoutSubcategory)),
            ]
            return (tally.total, category.name, value)
        }
        let sorted = rows.sorted { $0.total != $1.total ? $0.total > $1.total : $0.name < $1.name }
        return [
            "from": .string(from),
            "to": .string(s.today),
            "currency": .string(s.baseCurrency),
            "categories": .array(sorted.map(\.value)),
            "shared_merchants": .array(sharedMerchantPairs(categories: categories, tallies: tallies, key: key)),
            "without_category": ["records": .number(Double(lostRecords)), "total": .number(round2(lostTotal))],
        ]
    }

    /// Pairs of categories of one type whose records name the same merchants, most shared
    /// records first: the categories that mean the same thing.
    private nonisolated static func sharedMerchantPairs(
        categories: [AuditCategory],
        tallies: [String: AuditTally],
        key: (String, Bool) -> String
    ) -> [JSONValue] {
        struct Pair {
            var merchants: [(name: String, records: Int)] = []
            var records = 0
        }
        // Per merchant, the categories it fills, in the order the person keeps them.
        var byMerchant: [String: [(category: AuditCategory, records: Int)]] = [:]
        for category in categories {
            for (merchant, records) in tallies[key(category.name, category.isIncome)]?.merchants ?? [:] {
                byMerchant[merchant, default: []].append((category, records))
            }
        }
        var pairs: [String: (first: AuditCategory, second: AuditCategory, pair: Pair)] = [:]
        for (merchant, places) in byMerchant where places.count > 1 {
            for i in places.indices {
                for j in places.indices where j > i && places[i].category.isIncome == places[j].category.isIncome {
                    let (a, b) = places[i].category.id < places[j].category.id ? (places[i], places[j]) : (places[j], places[i])
                    let id = "\(a.category.id)|\(b.category.id)"
                    var entry = pairs[id] ?? (a.category, b.category, Pair())
                    entry.pair.merchants.append((merchant, a.records + b.records))
                    entry.pair.records += a.records + b.records
                    pairs[id] = entry
                }
            }
        }
        return pairs.values
            .sorted { $0.pair.records != $1.pair.records ? $0.pair.records > $1.pair.records : $0.first.name < $1.first.name }
            .prefix(auditPairLimit)
            .map { entry in
                let named = entry.pair.merchants
                    .sorted { $0.records != $1.records ? $0.records > $1.records : $0.name < $1.name }
                    .prefix(auditPairMerchantLimit)
                return [
                    "category_ids": .array([.string(entry.first.id), .string(entry.second.id)]),
                    "categories": .array([.string(entry.first.name), .string(entry.second.name)]),
                    "merchants": .array(named.map { JSONValue.string($0.name) }),
                    "records": .number(Double(entry.pair.records)),
                ]
            }
    }
}
