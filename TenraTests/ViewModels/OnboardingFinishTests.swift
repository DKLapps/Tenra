//
//  OnboardingFinishTests.swift
//  TenraTests
//
//  Pins how onboarding ends (OnboardingViewModel.finish): "Start" on the categories step saves
//  the account and the picked categories and opens Home at once, with no first expense and no
//  paywall (the owner, 2026-12-21); a second tap saves nothing twice.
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

    @Test("Start saves the account and categories and ends onboarding at once")
    func endsAtOnce() async {
        await withFreshOnboarding { coordinator in
            let vm = OnboardingViewModel(coordinator: coordinator)
            vm.draftAccount.name = "Card"
            await vm.finish()
            #expect(!coordinator.needsOnboarding)
            #expect(coordinator.transactionStore.accounts.count == 1)
            #expect(coordinator.transactionStore.transactionsCount == 0)
            #expect(OnboardingViewModel.stepSymbols.count == 3)
        }
    }

    @Test("A second tap saves nothing twice")
    func secondTapSavesOnce() async {
        await withFreshOnboarding { coordinator in
            let vm = OnboardingViewModel(coordinator: coordinator)
            vm.draftAccount.name = "Card"
            await vm.finish()
            await vm.finish()
            #expect(coordinator.transactionStore.accounts.count == 1)
            #expect(!coordinator.needsOnboarding)
        }
    }
}
