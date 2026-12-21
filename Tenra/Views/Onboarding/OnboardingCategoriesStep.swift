//
//  OnboardingCategoriesStep.swift
//  Tenra
//
//  Step 3: pick which preset expense categories to seed. Uses the shared
//  CategoryChip-based grid so visuals match the production category screen. The last step:
//  "Start" saves everything and opens Home (OnboardingViewModel.finish).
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
    }
}

#Preview("Onboarding — Categories") {
    let vm = OnboardingViewModel.makeForTesting()
    return NavigationStack {
        OnboardingCategoriesStep(vm: vm)
    }
}
