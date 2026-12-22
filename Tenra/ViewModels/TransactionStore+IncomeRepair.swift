//
//  TransactionStore+IncomeRepair.swift
//  Tenra
//
//  Versions before 1.13 saved every occurrence of a recurring series as an expense, a salary
//  included: the account lost the amount instead of gaining it. These records are never changed
//  silently (docs/decisions/2026-10-06): IncomeRepairView lists them and the person fixes them.
//

import Foundation

/// What an account gains when recurring income saved as an expense is fixed.
struct IncomeRepairBalanceChange: Identifiable, Equatable {
    let account: Account
    /// In the account's currency.
    let amount: Double
    var id: String { account.id }
}

extension TransactionStore {

    /// The occurrences of income series that are saved as expenses, the newest first, the
    /// planned one included. A name an income and an expense category share counts only when the
    /// series has an income already (`occurrenceType(of:)`): nothing else tells them apart.
    func incomeSavedAsExpense() -> [Transaction] {
        let index = transactionsBySeriesId
        return recurringSeries
            .filter { occurrenceType(of: $0) == .income }
            .flatMap { series in (index[series.id] ?? []).filter { $0.type == .expense } }
            .sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    /// What fixing `rows` adds to each account, in its currency: an expense becomes an income, so
    /// twice the amount. A planned row has not moved a balance yet and adds nothing.
    func balanceChange(savingAsIncome rows: [Transaction], today: Date = Date()) -> [IncomeRepairBalanceChange] {
        let today = DateFormatters.dateFormatter.string(from: today)
        var amounts: [String: Double] = [:]
        for row in rows where row.date <= today {
            guard let id = row.accountId, let account = accountById[id] else { continue }
            amounts[id, default: 0] += 2 * TransactionConversion.balanceAmount(of: row, inAccountCurrency: account.currency)
        }
        return accounts.compactMap { account in amounts[account.id].map { IncomeRepairBalanceChange(account: account, amount: $0) } }
    }

    /// Turns the rows into income as one bulk update; the balances follow. A row that is not on
    /// the list any more is skipped. Returns the number changed.
    @discardableResult
    func saveAsIncome(ids: Set<String>) async -> Int {
        let rows = incomeSavedAsExpense().filter { ids.contains($0.id) }
        guard !rows.isEmpty else { return 0 }
        return await updateBatch(rows.map { $0.withType(.income) }).count
    }
}
