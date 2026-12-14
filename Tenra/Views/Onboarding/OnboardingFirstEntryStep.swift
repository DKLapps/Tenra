//
//  OnboardingFirstEntryStep.swift
//  Tenra
//
//  The first expense, as the last step of onboarding (docs/plan-sales.md §5, A1 and A2, the
//  founder's choice for 1.11 on 2026-12-10). An amount and one of the categories picked a step
//  earlier, one tap each; the evening reminder sits below, on by default, so everyone is offered
//  it, not only those who already logged something. "Log it" saves the expense with the rest;
//  Without an amount and a category the button reads "Get started" and saves the rest, so it is
//  never off. ✕ means later and keeps the reminder's choice. It took the auto-capture step's place
//  (the founder, 2026-12-10): setting up auto-capture is on Home (AutoCaptureSetupCard). Then, to
//  a free person when the App Store has something to sell, Tenra Pro's paywall with its trial;
//  Home comes once it closes.
//

import SwiftUI

struct OnboardingFirstEntryStep: View {
    @Bindable var vm: OnboardingViewModel
    var appSettings: AppSettings = .makeDefault()

    @AppStorage(SpendingReminder.minutesKey) private var minutes = SpendingReminder.defaultMinutes

    private let columns = Array(repeating: GridItem(.flexible(), spacing: AppSpacing.md), count: 3)

    var body: some View {
        OnboardingPageContainer(
            progressStep: OnboardingViewModel.stepSymbols.count,
            title: String(localized: "onboarding.firstEntry.title"),
            subtitle: String(localized: "onboarding.firstEntry.subtitle"),
            primaryButtonTitle: vm.hasFirstEntry
                ? String(localized: "onboarding.firstEntry.save")
                : String(localized: "onboarding.cta.start"),
            primaryButtonEnabled: !vm.isFinishing,
            onPrimaryTap: {
                Task { await vm.finish() }
            },
            onSkip: {
                Task { await vm.skipFirstEntry() }
            },
            stepSymbols: OnboardingViewModel.stepSymbols
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    AmountInputView(
                        amount: $vm.draftFirstEntryAmount,
                        selectedCurrency: .constant(vm.draftCurrency),
                        errorMessage: nil,
                        baseCurrency: vm.draftCurrency,
                        accountCurrencies: [vm.draftCurrency],
                        appSettings: appSettings
                    )

                    // Three a row, as Home's grid (the owner's rule: 3 a row, one-line titles).
                    LazyVGrid(columns: columns, spacing: AppSpacing.xxl) {
                        ForEach(vm.firstEntryCategories) { selectable in
                            categoryCell(selectable.preset)
                        }
                    }
                    .padding(AppSpacing.xxs)

                    FormSection {
                        UniversalRow(
                            String(localized: "settings.spendingReminder.toggle"),
                            icon: "bell",
                            hint: String(format: String(localized: "spendingReminder.offer.message"), time),
                            accessory: .toggle($vm.remindInEvening)
                        )
                    }
                    // The onboarding stack centres its text; rows read from the leading edge.
                    .multilineTextAlignment(.leading)
                }
                .screenPadding()
                .padding(.top, AppSpacing.md)
            }
        }
        // The trial offer once the button saved everything (OnboardingViewModel.finish); closing
        // it, or a purchase, ends onboarding. Ended once the sheet is fully gone (`onDismiss`):
        // ending it as the binding turned false swapped onboarding for Home under a sheet still
        // closing, and the paywall showed again for a moment.
        .paywallSheet(isPresented: $vm.showingTrialOffer, source: .onboarding, onDismiss: {
            vm.trialOfferClosed()
        })
        .onChange(of: vm.showingTrialOffer) { _, showing in
            if showing { PremiumManager.shared.markOnboardingOfferShown() }
        }
    }

    private func categoryCell(_ preset: CategoryPreset) -> some View {
        let isSelected = vm.draftFirstEntryCategoryId == preset.id
        let iconName: String = {
            if case let .sfSymbol(symbol) = preset.iconSource { return symbol }
            return "questionmark.circle"
        }()
        return CategoryChip(
            category: String(localized: String.LocalizationValue(preset.nameKey)),
            type: preset.type,
            customCategories: [],
            isSelected: isSelected,
            onTap: { vm.draftFirstEntryCategoryId = preset.id },
            budgetProgress: nil,
            iconName: iconName,
            iconColor: Color(hex: preset.colorHex)
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSelected)
    }

    /// The reminder's time in the phone's format (20:00, 8:00 PM), as SpendingReminderOfferCard.
    private var time: String {
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

#Preview("Onboarding — First expense") {
    let vm = OnboardingViewModel.makeForTesting()
    return NavigationStack {
        OnboardingFirstEntryStep(vm: vm)
    }
}
