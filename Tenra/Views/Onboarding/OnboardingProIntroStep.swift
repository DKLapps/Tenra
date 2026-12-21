//
//  OnboardingProIntroStep.swift
//  Tenra
//
//  What Tenra Pro adds, between the first expense and the trial's paywall (the UI audit of
//  2026-12-21, owner's go the same day). Since 1.11 the paywall came straight after the first
//  expense and none of 46 people who saw it started a trial (on 1.10, after the auto-capture
//  pitch, 13 of 107 started a purchase). This page shows three things Pro does for someone who
//  tracks spending and how the trial runs (today free, a reminder two days before its end, then
//  the subscription unless cancelled). "Try for free" opens the paywall; ✕ means not now: Home.
//  Shown only to a free person when the App Store has something to sell
//  (`PremiumManager.onboardingOfferDue`); everything is saved before it.
//

import SwiftUI

struct OnboardingProIntroStep: View {
    @Bindable var vm: OnboardingViewModel

    var body: some View {
        OnboardingPageContainer(
            progressStep: OnboardingViewModel.stepSymbols.count,
            title: vm.hasFirstEntry
                ? String(localized: "onboarding.proIntro.title.logged")
                : String(localized: "onboarding.proIntro.title.ready"),
            subtitle: String(localized: "onboarding.proIntro.subtitle"),
            primaryButtonTitle: String(localized: "onboarding.proIntro.try"),
            onPrimaryTap: { vm.openTrialOffer() },
            onSkip: { vm.trialOfferClosed() },
            stepSymbols: OnboardingViewModel.stepSymbols
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    FormSection(header: String(localized: "onboarding.proIntro.features.header")) {
                        UniversalRow(
                            String(localized: "onboarding.proIntro.ten.title"),
                            icon: "sparkles",
                            hint: String(localized: "onboarding.proIntro.ten.hint")
                        )
                        UniversalRow(
                            String(localized: "onboarding.proIntro.import.title"),
                            icon: "doc.text",
                            hint: String(localized: "onboarding.proIntro.import.hint")
                        )
                        UniversalRow(
                            String(localized: "onboarding.proIntro.voice.title"),
                            icon: "mic.fill",
                            hint: String(localized: "onboarding.proIntro.voice.hint")
                        )
                    }

                    // The trial as it runs: TrialReminder comes `daysBefore` (2) days before its end.
                    FormSection(header: String(localized: "onboarding.proIntro.trial.header")) {
                        UniversalRow(String(localized: "onboarding.proIntro.trial.today"), icon: "gift")
                        UniversalRow(String(localized: "onboarding.proIntro.trial.reminder"), icon: "bell")
                        UniversalRow(String(localized: "onboarding.proIntro.trial.end"), icon: "calendar")
                    }
                }
                // The onboarding stack centres its text; rows read from the leading edge.
                .multilineTextAlignment(.leading)
                .screenPadding()
                .padding(.top, AppSpacing.md)
            }
        }
        // Saved already: no way back to the expense, only on (the button) or Home (✕).
        .navigationBarBackButtonHidden(true)
        // Closing the paywall, or a purchase, ends onboarding once the sheet is fully gone
        // (`onDismiss`): ending it as the binding turned false swapped onboarding for Home under a
        // sheet still closing, and the paywall showed again for a moment (1.11).
        .paywallSheet(isPresented: $vm.showingTrialOffer, source: .onboarding, onDismiss: {
            vm.trialOfferClosed()
        })
        .onAppear { PremiumManager.shared.markOnboardingOfferShown() }
    }
}
