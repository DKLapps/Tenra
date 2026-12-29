//
//  TrialOfferCard.swift
//  Tenra
//
//  Ten's offer of the Pro trial on Home, once the app is in use (PremiumManager.trialOfferDue:
//  three records). The onboarding offer comes before the person has seen what Tenra does; this
//  one comes when they have, a day after it at the earliest. An adapter over DesignKit's
//  NoticeCard with Ten on the left, as SpendingReminderOfferCard. "Try free" opens the paywall
//  (source `trial_offer`); either button ends the offer for good.
//

import SwiftUI

struct TrialOfferCard: View {
    /// Set once the card was tapped or hidden: Ten does not offer again.
    nonisolated static let doneKey = "tenra.premium.trialOfferDone.v1"

    let onTry: () -> Void
    let onHide: () -> Void

    var body: some View {
        NoticeCard(
            title: String(localized: "trialOffer.title"),
            message: String(localized: "trialOffer.message"),
            actionTitle: String(localized: "trialOffer.action"),
            actionSystemImage: "crown",
            action: onTry,
            hideLabel: String(localized: "assistant.notice.hide"),
            onHide: onHide
        ) {
            ParticleCreature(mood: .happy, style: .compact)
                .frame(width: NoticeCardMetrics.leadingSize, height: NoticeCardMetrics.leadingSize)
                .accessibilityHidden(true)
        }
    }
}

#Preview {
    TrialOfferCard(onTry: {}, onHide: {})
        .screenPadding()
}
