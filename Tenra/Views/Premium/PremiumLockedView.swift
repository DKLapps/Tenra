//
//  PremiumLockedView.swift
//  Tenra
//
//  Reusable "this is a Pro feature" placeholder for whole-tab gates (Voice, Import).
//  When the user becomes Pro, the host view re-renders (isPro is observable) and
//  swaps this out for the real feature — no manual refresh needed.
//

import SwiftUI

struct PremiumLockedView: View {
    let icon: String
    let title: String
    let message: String
    /// The gate, for the paywall's `paywall_source`.
    let source: PaywallSource

    @State private var showPaywall = false

    var body: some View {
        VStack(spacing: AppSpacing.xxl) {
            Spacer()

            // A tile from 44 pt (DesignKit 7.0.0): the symbol on its pale disc, about as large as before.
            HeroSymbol(systemImage: icon)

            VStack(spacing: AppSpacing.sm) {
                Text(title)
                    .font(AppTypography.h3)
                    .multilineTextAlignment(.center)

                Text(message)
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.xxxl)
            }

            Button {
                HapticManager.light()
                showPaywall = true
            } label: {
                Label(String(localized: "premium.unlock"), symbol: "crown.fill")
            }
            .dsButton()
            .padding(.horizontal, AppSpacing.xxxl)

            Spacer()
        }
        .paywallSheet(isPresented: $showPaywall, source: source)
    }
}
