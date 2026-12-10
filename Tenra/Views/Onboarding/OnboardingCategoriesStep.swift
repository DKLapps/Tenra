//
//  OnboardingCategoriesStep.swift
//  Tenra
//
//  Step 3: pick which preset expense categories to seed. Uses the shared
//  CategoryChip-based grid so visuals match the production category screen. "Next" goes to
//  the first expense, which saves everything (OnboardingViewModel.finish).
//

import SwiftUI

struct OnboardingCategoriesStep: View {
    @Bindable var vm: OnboardingViewModel

    private var nextTitle: String {
        let count = vm.selectedPresetCount
        return String(format: String(localized: "onboarding.cta.nextWithCount"), count)
    }

    var body: some View {
        OnboardingPageContainer(
            progressStep: 3,
            title: String(localized: "onboarding.categories.title"),
            subtitle: String(localized: "onboarding.categories.subtitle"),
            primaryButtonTitle: nextTitle,
            primaryButtonEnabled: vm.canFinish,
            onPrimaryTap: {
                vm.advanceToFirstEntryStep()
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
