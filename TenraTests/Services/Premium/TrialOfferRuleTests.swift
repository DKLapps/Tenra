//
//  TrialOfferRuleTests.swift
//  TenraTests
//
//  Pins when Ten's card on Home offers the Pro trial (PremiumManager.trialOfferDue): a free
//  person who never had Pro, ten records or a week with three, once, when the App Store has
//  something to sell, and not within a day of the onboarding offer.
//

import Testing
import Foundation
@testable import Tenra

struct TrialOfferRuleTests {

    private let now = Date(timeIntervalSince1970: 1_793_900_000)
    private let day: TimeInterval = 86_400

    private func due(
        isPro: Bool = false,
        hadPro: Bool = false,
        canSell: Bool = true,
        done: Bool = false,
        entries: Int = 10,
        installedDaysAgo: Double? = 1,
        onboardingOfferHoursAgo: Double? = nil
    ) -> Bool {
        PremiumManager.trialOfferDue(
            isPro: isPro, hadPro: hadPro, canSell: canSell, done: done,
            transactionCount: entries,
            installedAt: installedDaysAgo.map { now.addingTimeInterval(-$0 * day) },
            onboardingOfferShown: onboardingOfferHoursAgo.map { now.addingTimeInterval(-$0 * 3_600) },
            now: now
        )
    }

    @Test("Ten records are enough, whatever the day")
    func tenRecords() {
        #expect(due(entries: 10, installedDaysAgo: 0))
        #expect(!due(entries: 9, installedDaysAgo: 2))
    }

    @Test("A week since install with three records")
    func aWeekWithThree() {
        #expect(due(entries: 3, installedDaysAgo: 7))
        #expect(!due(entries: 3, installedDaysAgo: 6.9))
        #expect(!due(entries: 2, installedDaysAgo: 30))
        #expect(!due(entries: 5, installedDaysAgo: nil))
    }

    @Test("Never for Pro, after a trial or a purchase, or once the card is done")
    func onlyOnceForFree() {
        #expect(!due(isPro: true))
        #expect(!due(hadPro: true))
        #expect(!due(done: true))
    }

    @Test("Not when the App Store has nothing to sell")
    func needsSomethingToSell() {
        #expect(!due(canSell: false))
    }

    @Test("Not within a day of the onboarding offer")
    func dayAfterOnboardingOffer() {
        #expect(!due(onboardingOfferHoursAgo: 23))
        #expect(due(onboardingOfferHoursAgo: 25))
    }
}
