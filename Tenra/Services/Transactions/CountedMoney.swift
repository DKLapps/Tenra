//
//  CountedMoney.swift
//  Tenra
//
//  An account with "Include in balance" off (`Account.includeInBalance`) is out of the figures on
//  Home, in Analytics, in the categories and their limits too, as the toggle's hint says: what is
//  spent from it and what comes to it are not counted. History and the account's own screen keep
//  every row; so do the lists on a category's and a merchant's screen.
//

import Foundation

/// The one filter behind that rule. Pure: runs on any actor, over a copy of the data.
nonisolated struct CountedMoney: Sendable, Equatable {
    /// Accounts whose income and expenses do not count. Loans are never here: a payment counts by
    /// the account that pays it.
    let excludedAccountIds: Set<String>

    init(accounts: [Account]) {
        excludedAccountIds = Set(accounts.lazy.filter { !$0.includeInBalance && !$0.isLoan }.map(\.id))
    }

    /// Income or an expense of an excluded account. A transfer or a deposit's top-up is neither.
    func isExcluded(_ transaction: Transaction) -> Bool {
        guard let id = transaction.accountId, excludedAccountIds.contains(id) else { return false }
        switch transaction.type.summaryContribution(isFuture: false) {
        case .income, .expense, .plannedExpense: return true
        case .internalTransfer, .ignored: return false
        }
    }

    func transactions(_ all: [Transaction]) -> [Transaction] {
        guard !excludedAccountIds.isEmpty else { return all }
        return all.filter { !isExcluded($0) }
    }

    /// The payments and incomes that repeat; one with no account counts.
    func series(_ all: [RecurringSeries]) -> [RecurringSeries] {
        guard !excludedAccountIds.isEmpty else { return all }
        return all.filter { series in series.accountId.map { !excludedAccountIds.contains($0) } ?? true }
    }

    /// Loans last paid from an excluded account: the next payment is not expected from the counted
    /// ones. `all` is the unfiltered list.
    func loansPaidElsewhere(_ all: [Transaction]) -> Set<String> {
        guard !excludedAccountIds.isEmpty else { return [] }
        var last: [String: (date: String, excluded: Bool)] = [:]
        for tx in all where tx.type == .loanPayment {
            guard let loan = tx.targetAccountId, tx.date >= last[loan]?.date ?? "" else { continue }
            last[loan] = (tx.date, isExcluded(tx))
        }
        return Set(last.lazy.filter(\.value.excluded).map(\.key))
    }
}
