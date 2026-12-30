//
//  CountedMoneyTests.swift
//  TenraTests
//
//  An account outside the total balance is outside Home's and Analytics' figures too (owner's
//  decision, 2026-12-30): its income and expenses do not count, transfers stay, and turning the
//  toggle back brings everything back.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
struct CountedMoneyTests {

    private static let accounts = [
        Account(id: "card", name: "Card", currency: "KZT"),
        Account(id: "shared", name: "Shared", currency: "KZT", includeInBalance: false)
    ]

    private static func tx(
        _ id: String, _ amount: Double, _ type: TransactionType, account: String?, to target: String? = nil,
        date: String = "2026-10-10"
    ) -> Transaction {
        Transaction(
            id: id, date: date, description: id, amount: amount, currency: "KZT", type: type,
            category: "Food", accountId: account, targetAccountId: target
        )
    }

    private static let rows = [
        tx("mine", 1_000, .expense, account: "card"),
        tx("noAccount", 200, .expense, account: nil),
        tx("theirs", 30_000, .expense, account: "shared"),
        tx("theirPay", 90_000, .income, account: "shared"),
        tx("theirLoan", 50_000, .loanPayment, account: "shared", to: "loan"),
        tx("move", 5_000, .internalTransfer, account: "shared", to: "card")
    ]

    @Test("Only the money of the excluded account is left out, its transfers stay")
    func leavesOutItsMoney() {
        let counted = CountedMoney(accounts: Self.accounts).transactions(Self.rows)
        #expect(counted.map(\.id) == ["mine", "noAccount", "move"])
    }

    @Test("The summary of the counted rows is what was spent from the counted accounts")
    func summary() {
        let summary = SummaryCalculator.compute(
            transactions: CountedMoney(accounts: Self.accounts).transactions(Self.rows),
            filterStart: FastDateParser.date(from: "2026-10-01")!, filterEnd: FastDateParser.date(from: "2026-11-01")!,
            baseCurrency: "KZT", now: FastDateParser.date(from: "2026-10-20")!
        )
        #expect(summary.totalExpenses == 1_200)
        #expect(summary.totalIncome == 0)
    }

    @Test("Every account counted: nothing changes")
    func nothingExcluded() {
        let counted = CountedMoney(accounts: [Self.accounts[0]])
        #expect(counted.transactions(Self.rows).count == Self.rows.count)
        #expect(counted != CountedMoney(accounts: Self.accounts))
    }

    @Test("A payment to an excluded loan counts by the account that pays it")
    func loanCountsByPayer() {
        let info = LoanInfo(
            bankName: "Bank", loanType: .annuity, originalPrincipal: 500_000, interestRateAnnual: 0, termMonths: 12,
            startDate: "2026-01-01", paymentDay: 10
        )
        let loan = Account(id: "loan", name: "Loan", currency: "KZT", loanInfo: info, includeInBalance: false)
        let counted = CountedMoney(accounts: Self.accounts + [loan])
        #expect(counted.excludedAccountIds == ["shared"])
        #expect(!counted.isExcluded(Self.tx("pay", 50_000, .loanPayment, account: "card", to: "loan")))
    }

    @Test("A loan is paid elsewhere while its last payment came from an excluded account")
    func loansPaidElsewhere() {
        let counted = CountedMoney(accounts: Self.accounts)
        #expect(counted.loansPaidElsewhere(Self.rows) == ["loan"])
        let now = Self.rows + [Self.tx("mineNow", 50_000, .loanPayment, account: "card", to: "loan", date: "2026-11-10")]
        #expect(counted.loansPaidElsewhere(now).isEmpty)
    }

    @Test("A series on the excluded account is left out, one with no account stays")
    func series() {
        func series(_ id: String, _ account: String?) -> RecurringSeries {
            RecurringSeries(
                id: id, amount: 1_000, currency: "KZT", category: "Food", description: id, accountId: account,
                frequency: .monthly, startDate: "2026-01-01"
            )
        }
        let all = [series("a", "card"), series("b", "shared"), series("c", nil)]
        #expect(CountedMoney(accounts: Self.accounts).series(all).map(\.id) == ["a", "c"])
    }
}
