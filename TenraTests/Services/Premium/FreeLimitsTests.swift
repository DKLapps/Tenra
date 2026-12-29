//
//  FreeLimitsTests.swift
//  TenraTests
//
//  What the free plan holds (FreeLimits.swift): the numbers are the owner's decision of
//  2026-12-29, and a limit stops adding only, never what is kept.
//

import Foundation
import Testing
@testable import Tenra

@MainActor
struct FreeLimitsTests {

    @Test("The free places of each section")
    func counts() {
        #expect(FreeLimit.accounts.count == 3)
        #expect(FreeLimit.deposits.count == 1)
        #expect(FreeLimit.loans.count == 1)
        #expect(FreeLimit.debts.count == 3)
        #expect(FreeLimit.assets.count == 1)
    }

    @Test("Room until the limit, none at it or above it, always with Pro", arguments: FreeLimit.allCases)
    func room(limit: FreeLimit) {
        #expect(limit.allowsAnother(kept: 0, isPro: false))
        #expect(limit.allowsAnother(kept: limit.count - 1, isPro: false))
        #expect(!limit.allowsAnother(kept: limit.count, isPro: false))
        // Kept from before the limits, or from Pro: it stays, one more needs Pro.
        #expect(!limit.allowsAnother(kept: limit.count + 5, isPro: false))
        #expect(limit.allowsAnother(kept: limit.count + 5, isPro: true))
    }

    private static let december = Date(timeIntervalSince1970: 1_798_500_000) // 2026-12-28 UTC
    private static let january = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 UTC
    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test("Ten voice records a month, and a new month starts over")
    func voice() {
        var usage = FreeUsage()
        #expect(usage.voiceLeft(now: Self.december, calendar: Self.utc) == 10)
        for _ in 0..<12 { usage = usage.recordingVoice(now: Self.december, calendar: Self.utc) }
        #expect(usage.voiceLeft(now: Self.december, calendar: Self.utc) == 0)
        #expect(usage.voiceLeft(now: Self.january, calendar: Self.utc) == 10)
        usage = usage.recordingVoice(now: Self.january, calendar: Self.utc)
        #expect(usage.voiceLeft(now: Self.january, calendar: Self.utc) == 9)
    }

    @Test("One imported file, ever")
    func imports() {
        let usage = FreeUsage()
        #expect(usage.importsLeft == 1)
        #expect(usage.recordingImport().importsLeft == 0)
        #expect(usage.recordingImport().recordingImport().importsLeft == 0)
    }

    @Test("What is counted: open debts, held assets, loans still paid, accounts without both")
    func kept() async {
        let debts = DebtStore(repository: nil)
        await debts.add(PersonalDebt(id: "d_1", direction: .iOwe, person: "A", amount: 100, currency: "KZT"))
        await debts.add(PersonalDebt(id: "d_2", direction: .owedToMe, person: "B", amount: 100, currency: "KZT"))
        await debts.addRepayment(DebtRepayment(amount: 100, date: Self.december), to: "d_2")
        #expect(debts.openCount == 1)

        let accounts = [
            Account(id: "a", name: "Cash", currency: "KZT", balance: 0),
            Account(id: "b", name: "Card", currency: "KZT", balance: 0),
        ]
        let kept = AppCoordinator.kept(accounts: accounts, debts: debts, assets: AssetStore(repository: nil))
        #expect(kept == [.accounts: 2, .deposits: 0, .loans: 0, .debts: 1, .assets: 0])
        #expect(AppCoordinator.freePlaces(kept) == "deposits 0 of 1 free, loans 0 of 1 free, debts 1 of 3 free, assets 0 of 1 free")

        // Nothing loaded yet says nothing, instead of "none".
        #expect(AppCoordinator.kept(accounts: [], debts: nil, assets: nil).isEmpty)
        #expect(AppCoordinator.freePlaces([:]) == nil)
    }
}
