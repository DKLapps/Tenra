//
//  OnboardingFirstEntryTests.swift
//  TenraTests
//
//  Pins the first expense at the end of onboarding (docs/plan-sales.md §5 A1 and A2, the
//  founder's choice for 1.11): the categories step goes on to it; its button saves the expense
//  with the account and categories when an amount and a category are given, and the rest alone
//  without them; the evening reminder, on by default, is turned on by the button and by the ✕ of
//  this step, never by the ✕ of an earlier one.
//

import Testing
import Foundation
@testable import Tenra

// `.sharedProcessState`: reads and writes the process-wide onboarding flag (UserDefaults
// standard), put back after each test.
@MainActor
@Suite("Onboarding first expense", .serialized, .sharedProcessState)
struct OnboardingFirstEntryTests {

    private final class ReminderSpy {
        var calls = 0
    }

    private func withFreshOnboarding(_ body: (AppCoordinator) async throws -> Void) async rethrows {
        let wasCompleted = OnboardingState.isCompleted
        OnboardingState.reset()
        defer { if wasCompleted { OnboardingState.markCompleted() } else { OnboardingState.reset() } }
        let name = "OnboardingFirstEntryTests.\(UUID().uuidString)"
        let repository = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: name + ".data")!)
        let coordinator = AppCoordinator(repository: repository, formatDefaults: UserDefaults(suiteName: name)!)
        try await body(coordinator)
    }

    private func model(_ coordinator: AppCoordinator, spy: ReminderSpy) -> OnboardingViewModel {
        let vm = OnboardingViewModel(coordinator: coordinator, offersTrial: { false }, turnOnReminder: { spy.calls += 1 })
        vm.draftAccount.name = "Card"
        return vm
    }

    @Test func theCategoriesStepGoesOnToTheFirstExpense() {
        let vm = OnboardingViewModel.makeForTesting()
        vm.path = [.currency, .account, .categories]
        vm.advanceToFirstEntryStep()
        #expect(vm.path == [.currency, .account, .categories, .firstEntry])
        // Four steps in the indicator: Tenra's three and the first expense.
        #expect(OnboardingViewModel.stepSymbols.count == 4)
        #expect(vm.remindInEvening)
    }

    @Test func theButtonSavesWithAnAmountAndACategoryOnly() {
        let vm = OnboardingViewModel.makeForTesting()
        #expect(!vm.hasFirstEntry)
        vm.draftFirstEntryAmount = "4500"
        #expect(!vm.hasFirstEntry)
        vm.draftFirstEntryCategoryId = vm.firstEntryCategories.first?.id
        #expect(vm.hasFirstEntry)
        vm.draftFirstEntryAmount = "0"
        #expect(!vm.hasFirstEntry)
        #expect(vm.firstEntryCategories.count == 6)
    }

    @Test("The expense is saved today on the new account, in the category picked")
    func savesTheExpense() async throws {
        try await withFreshOnboarding { coordinator in
            let spy = ReminderSpy()
            let vm = model(coordinator, spy: spy)
            vm.draftCurrency = "KZT"
            vm.draftFirstEntryAmount = "4500"
            let preset = try #require(vm.firstEntryCategories.first?.preset)
            vm.draftFirstEntryCategoryId = preset.id
            await vm.finish()
            #expect(!coordinator.needsOnboarding)
            let account = try #require(coordinator.transactionStore.accounts.first)
            let transactions = coordinator.transactionStore.transactions
            #expect(transactions.count == 1)
            let transaction = try #require(transactions.first)
            #expect(transaction.amount == 4500)
            #expect(transaction.type == .expense)
            #expect(transaction.currency == "KZT")
            #expect(transaction.accountId == account.id)
            #expect(transaction.category == String(localized: String.LocalizationValue(preset.nameKey)))
            #expect(transaction.date == DateFormatters.dateFormatter.string(from: Date()))
            #expect(spy.calls == 1)
        }
    }

    @Test("Without an amount the button saves the rest and no expense; the reminder as switched")
    func noExpenseWithoutAnAmount() async {
        await withFreshOnboarding { coordinator in
            let spy = ReminderSpy()
            let vm = model(coordinator, spy: spy)
            vm.remindInEvening = false
            await vm.finish()
            #expect(!coordinator.needsOnboarding)
            #expect(coordinator.transactionStore.accounts.count == 1)
            #expect(coordinator.transactionStore.transactions.isEmpty)
            #expect(spy.calls == 0)
        }
    }

    @Test("The ✕ of the last step keeps the reminder; the ✕ of an earlier step does not ask")
    func theCrossAndTheReminder() async {
        await withFreshOnboarding { coordinator in
            let spy = ReminderSpy()
            let vm = model(coordinator, spy: spy)
            vm.draftFirstEntryAmount = "4500"
            vm.draftFirstEntryCategoryId = vm.firstEntryCategories.first?.id
            await vm.skipFirstEntry()
            #expect(!coordinator.needsOnboarding)
            #expect(coordinator.transactionStore.transactions.isEmpty)
            #expect(spy.calls == 1)
        }
        await withFreshOnboarding { coordinator in
            let spy = ReminderSpy()
            let vm = model(coordinator, spy: spy)
            await vm.skip()
            #expect(spy.calls == 0)
        }
    }
}
