//
//  TrialOfferRuleTests.swift
//  TenraTests
//
//  Pins when Ten's card on Home offers the Pro trial (PremiumManager.trialOfferDue): a free
//  person who never had Pro, from three records, once, when the App Store has something to sell,
//  and not within a day of the onboarding offer.
//

import Testing
import Foundation
@testable import Tenra

struct TrialOfferRuleTests {

    private let now = Date(timeIntervalSince1970: 1_793_900_000)

    private func due(
        isPro: Bool = false,
        hadPro: Bool = false,
        canSell: Bool = true,
        done: Bool = false,
        entries: Int = 3,
        onboardingOfferHoursAgo: Double? = nil
    ) -> Bool {
        PremiumManager.trialOfferDue(
            isPro: isPro, hadPro: hadPro, canSell: canSell, done: done, transactionCount: entries,
            onboardingOfferShown: onboardingOfferHoursAgo.map { now.addingTimeInterval(-$0 * 3_600) },
            now: now
        )
    }

    @Test("From the third record, not before")
    func threeRecords() {
        #expect(due(entries: 3))
        #expect(due(entries: 40))
        #expect(!due(entries: 2))
        #expect(!due(entries: 0))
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

    @Test("Waits a day after the trial offer at the end of onboarding")
    func waitsAfterOnboardingOffer() {
        #expect(!due(onboardingOfferHoursAgo: 1))
        #expect(due(onboardingOfferHoursAgo: 25))
    }
}
