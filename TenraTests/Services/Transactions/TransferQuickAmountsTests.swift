//
//  TransferQuickAmountsTests.swift
//  TenraTests
//
//  The ready amounts of a transfer in tenge and in another currency.
//

import Testing
@testable import Tenra

@Suite("TransferQuickAmounts")
struct TransferQuickAmountsTests {
    @Test("tenge get 50, 100 and 150 thousand")
    func tenge() {
        #expect(TransferQuickAmounts.amounts(in: "KZT") { amount, _ in amount } == [50_000, 100_000, 150_000])
    }

    @Test("another currency gets round amounts of about the same worth")
    func otherCurrencies() {
        #expect(TransferQuickAmounts.amounts(in: "USD") { _, _ in 96 } == [100, 200, 300])
        #expect(TransferQuickAmounts.amounts(in: "RUB") { _, _ in 8_700 } == [10_000, 20_000, 30_000])
        #expect(TransferQuickAmounts.amounts(in: "JPY") { _, _ in 15_100 } == [20_000, 40_000, 60_000])
    }

    @Test("next to All there are two at most, and none the account cannot pay")
    func upToBalance() {
        func tenge(_ balance: Double) -> [Double] {
            TransferQuickAmounts.amounts(in: "KZT", upTo: balance) { amount, _ in amount }
        }
        #expect(tenge(412_300) == [50_000, 100_000])
        #expect(tenge(70_000) == [50_000])
        #expect(tenge(50_000).isEmpty)
        #expect(tenge(35_000).isEmpty)
    }

    @Test("without a rate the amounts are still round")
    func noRate() {
        #expect(TransferQuickAmounts.amounts(in: "EUR") { _, _ in nil } == [100, 200, 300])
        #expect(TransferQuickAmounts.roundStep(near: 0) == 1)
    }
}
