//
//  OnboardingFinishTests.swift
//  TenraTests
//
//  Pins how onboarding ends (OnboardingViewModel.finish): "Start" on the categories step saves
//  the account and the picked categories, then the trial's paywall comes up when the App Store
//  has something to sell and the person is not Pro, straight after that button (the owner,
//  2026-12-29), and onboarding ends once it is closed; without an offer it ends at once; a
//  second tap saves nothing twice.
//

import Testing
import Foundation
@testable import Tenra

// `.sharedProcessState`: reads and writes the process-wide onboarding flag (UserDefaults
// standard), put back after each test.
@MainActor
@Suite("Onboarding finish", .serialized, .sharedProcessState)
struct OnboardingFinishTests {

    /// Runs `body` on a coordinator that still needs onboarding, then puts the flag back.
    private func withFreshOnboarding(_ body: (AppCoordinator) async throws -> Void) async rethrows {
        let wasCompleted = OnboardingState.isCompleted
        OnboardingState.reset()
        defer { if wasCompleted { OnboardingState.markCompleted() } else { OnboardingState.reset() } }
        let name = "OnboardingFinishTests.\(UUID().uuidString)"
        let repository = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: name + ".data")!)
        let coordinator = AppCoordinator(repository: repository, formatDefaults: UserDefaults(suiteName: name)!)
        try await body(coordinator)
    }

    private func model(_ coordinator: AppCoordinator, offers: Bool) -> OnboardingViewModel {
        let vm = OnboardingViewModel(coordinator: coordinator, offersTrial: { offers })
        vm.draftAccount.name = "Card"
        return vm
    }

    @Test("Offered to a free person when the App Store has something to sell")
    func offerRule() {
        #expect(PremiumManager.onboardingOfferDue(isPro: false, canSell: true))
        #expect(!PremiumManager.onboardingOfferDue(isPro: true, canSell: true))
        #expect(!PremiumManager.onboardingOfferDue(isPro: false, canSell: false))
    }

    @Test("Start saves everything, then offers the trial; onboarding ends when the paywall closes")
    func waitsForTheOffer() async {
        await withFreshOnboarding { coordinator in
            let vm = model(coordinator, offers: true)
            await vm.finish()
            #expect(vm.showingTrialOffer)
            #expect(coordinator.needsOnboarding)
            #expect(coordinator.transactionStore.accounts.count == 1)
            vm.trialOfferClosed()
            #expect(!vm.showingTrialOffer)
            #expect(!coordinator.needsOnboarding)
        }
    }

    @Test("A second tap while the offer is up saves nothing twice and keeps the offer")
    func secondTapKeepsTheOffer() async {
        await withFreshOnboarding { coordinator in
            let vm = model(coordinator, offers: true)
            await vm.finish()
            await vm.finish()
            #expect(vm.showingTrialOffer)
            #expect(coordinator.needsOnboarding)
            #expect(coordinator.transactionStore.accounts.count == 1)
            vm.trialOfferClosed()
            vm.trialOfferClosed()
            #expect(!coordinator.needsOnboarding)
        }
    }

    @Test("Without an offer, Start saves the account and categories and ends onboarding at once")
    func endsAtOnceWithoutOffer() async {
        await withFreshOnboarding { coordinator in
            let vm = model(coordinator, offers: false)
            await vm.finish()
            #expect(!vm.showingTrialOffer)
            #expect(!coordinator.needsOnboarding)
            #expect(coordinator.transactionStore.accounts.count == 1)
            #expect(coordinator.transactionStore.transactionsCount == 0)
            #expect(OnboardingViewModel.stepSymbols.count == 3)
        }
    }

    @Test("A second tap saves nothing twice")
    func secondTapSavesOnce() async {
        await withFreshOnboarding { coordinator in
            let vm = model(coordinator, offers: false)
            await vm.finish()
            await vm.finish()
            #expect(coordinator.transactionStore.accounts.count == 1)
            #expect(!coordinator.needsOnboarding)
        }
    }
}
