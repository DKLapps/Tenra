//
//  AccountsTotal.swift
//  Tenra
//
//  What a set of accounts holds together, in one currency: the Finances card and the accounts
//  list show the same number.
//

import Foundation

enum AccountsTotal {
    /// The balances converted to `currency` and summed; a balance without a rate counts as it is.
    static func sum(of accounts: [Account], balances: [String: Double], in currency: String) async -> Double {
        let parts = accounts.map { (currency: $0.currency, balance: balances[$0.id] ?? 0) }
        return await withTaskGroup(of: Double.self) { group in
            for part in parts {
                group.addTask {
                    if part.currency == currency { return part.balance }
                    return await CurrencyConverter.convert(amount: part.balance, from: part.currency, to: currency)
                        ?? part.balance
                }
            }
            var sum: Double = 0
            for await value in group { sum += value }
            return sum
        }
    }
}
