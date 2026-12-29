//
//  PremiumConfig.swift
//  Tenra
//
//  Central, dependency-free constants for the Premium / "Tenra Pro" feature.
//  Kept separate from PremiumManager so non-RevenueCat code (feature gates,
//  paywall triggers, tests) can reference IDs without importing the SDK.
//
//  See docs/promotion-plan.md §2 for the model and the prices.
//

import Foundation

enum PremiumConfig {

    /// RevenueCat **public** SDK key (the `appl_…` key from
    /// RevenueCat Dashboard → Project Settings → API Keys → Apple App Store).
    /// This is a publishable key; it is safe to ship in the binary.
    /// Empty until configured — `PremiumManager.configure()` no-ops while empty,
    /// so the app keeps working (everyone is treated as free) before setup.
    static let revenueCatAPIKey = "appl_dEBwbjgzTzQVFNRAwobsnHHvQFQ"

    /// RevenueCat **entitlement** identifier that unlocks Pro features.
    /// Must match the entitlement created in the RevenueCat dashboard exactly.
    static let entitlementID = "pro"

    /// RevenueCat **offering** identifier whose packages the paywall renders.
    /// "default" is RevenueCat's conventional current-offering id.
    static let offeringID = "default"

    /// StoreKit product identifiers. These must match BOTH:
    ///   • App Store Connect → in-app purchases / subscriptions, AND
    ///   • the products attached to the RevenueCat offering above.
    enum Product {
        static let monthly  = "tenra.pro.monthly"
        static let annual   = "tenra.pro.annual"
        static let lifetime = "tenra.pro.lifetime"
    }

    // MARK: - Free-tier limits

    /// Maximum number of accounts a free (non-Pro) user can create.
    /// The daily logging loop stays free; scale + depth is Pro. See strategy doc §3.
    nonisolated static let freeAccountLimit = 3

    /// The rest of what the free plan holds (`FreeLimit`, `FreeUsage`): every section is open,
    /// Pro lifts how many (owner's decision, 2026-12-29).
    enum Free {
        nonisolated static let deposits = 1
        nonisolated static let loans = 1
        nonisolated static let debts = 3
        nonisolated static let assets = 1
        /// Records said by voice; they are read on the phone, so they spend none of Ten's answers.
        nonisolated static let voiceRecordsPerMonth = 10
        /// Statement or CSV files. A statement given to Ten spends one of his answers instead.
        nonisolated static let imports = 1
    }

    /// The AI assistant's free allowance (docs/promotion-plan.md §2, domains/assistant.md §11):
    /// enough to get hooked in the first week, then a taste every month. An action is one
    /// question the assistant answers. Counted on the device (`AssistantUsageStore`).
    enum Assistant {
        nonisolated static let trialActions = 30
        nonisolated static let trialDays = 7
        nonisolated static let monthlyActions = 10
    }

    // MARK: - Founding Users

    /// The first moment a new download got a Pro build. An Apple Account whose first download
    /// of Tenra (`AppTransaction.originalPurchaseDate`, production App Store only) is earlier
    /// is a Founding User on any device, after any reinstall (see FoundingUserPolicy).
    ///
    /// Version 1.0.1, the first with Tenra Pro, went on sale on about 2026-07-09
    /// (docs/promotion-plan.md §1, releases; build 4 was uploaded 2026-07-03). The exact
    /// release time is not recorded in the repo, so the cutoff is the END of that day in
    /// Kazakhstan, 2026-07-10 00:00 UTC+5: the uncertain day counts in the user's favour.
    /// Build numbers can't be used instead: they restart at 1 with every marketing version.
    /// ⚠️ Confirm against App Store Connect (version 1.0.1's release date) and adjust.
    nonisolated static let foundingUserDownloadCutoff = Date(timeIntervalSince1970: 1_783_623_600)
}

/// Which gate opened the paywall: RevenueCat's subscriber attribute `paywall_source`, so a
/// trial or a purchase can be traced to the feature that sold it (docs/promotion-plan.md §6).
/// Written only by `PremiumManager.notePaywallShown(from:)`.
///
/// The raw value is also the gate's RevenueCat placement (`placementID`): a placement set up in
/// the dashboard under this identifier gives the gate its own paywall without a release
/// (`PremiumManager.paywallOffer(for:)`, promotion-plan §2). Renaming a case breaks both.
enum PaywallSource: String, Sendable, CaseIterable {
    case accountAdd = "account_add"
    case depositAdd = "deposit_add"
    case loanAdd = "loan_add"
    case debtAdd = "debt_add"
    case assetAdd = "asset_add"
    case assetEstimate = "asset_estimate"
    case voice
    case importStatement = "import"
    case assistant
    case assistantAttachment = "assistant_attachment"
    case insights
    case settings
    /// The trial offer at the end of onboarding (OnboardingViewModel).
    case onboarding
    /// Ten's card on Home offering the trial to someone who kept using the app
    /// (`PremiumManager.trialOfferDue`, TrialOfferCard).
    case trialOffer = "trial_offer"

    /// The RevenueCat placement identifier of this gate: the same as `paywall_source`.
    var placementID: String { rawValue }
}
