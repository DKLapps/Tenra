//
//  OnboardingCategoriesStep.swift
//  Tenra
//
//  Step 3: pick which preset expense categories to seed. Uses the shared
//  CategoryChip-based grid so visuals match the production category screen. The last step:
//  "Start" saves everything (OnboardingViewModel.finish), then, to a free person when the App
//  Store has something to sell, Tenra Pro's paywall with its trial; Home comes once it closes.
//

import SwiftUI

struct OnboardingCategoriesStep: View {
    @Bindable var vm: OnboardingViewModel

    var body: some View {
        OnboardingPageContainer(
            progressStep: 3,
            title: String(localized: "onboarding.categories.title"),
            subtitle: String(localized: "onboarding.categories.subtitle"),
            primaryButtonTitle: String(localized: "onboarding.cta.start"),
            primaryButtonEnabled: vm.canFinish,
            onPrimaryTap: {
                Task { await vm.finish() }
            },
            onSkip: {
                Task { await vm.skip() }
            },
            stepSymbols: OnboardingViewModel.stepSymbols
        ) {
            ScrollView {
                // Three a row, as Home's grid (the owner's rule: 3 a row, one-line titles).
                OnboardingCategoryGrid(presets: $vm.draftCategories, columns: 3)
                    .screenPadding()
                    .padding(.top, AppSpacing.md)
            }
        }
        // The trial offer once the button saved everything; closing it, or a purchase, ends
        // onboarding. Ended once the sheet is fully gone (`onDismiss`): ending it as the binding
        // turned false swapped onboarding for Home under a sheet still closing, and the paywall
        // showed again for a moment.
        .paywallSheet(isPresented: $vm.showingTrialOffer, source: .onboarding, onDismiss: {
            vm.trialOfferClosed()
        })
        .onChange(of: vm.showingTrialOffer) { _, showing in
            if showing { PremiumManager.shared.markOnboardingOfferShown() }
        }
    }
}

#Preview("Onboarding — Categories") {
    let vm = OnboardingViewModel.makeForTesting()
    return NavigationStack {
        OnboardingCategoriesStep(vm: vm)
    }
}
