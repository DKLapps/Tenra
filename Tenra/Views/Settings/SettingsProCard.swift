//
//  SettingsProCard.swift
//  Tenra
//
//  Tenra Pro at the top of Settings: one card on DesignKit's drifting AuroraBackground. A free
//  user sees what Pro lifts and "Get Pro", which opens the paywall (PaywallSheet). A subscriber
//  sees the plan with its renewal date and "Manage"; when the renewal's payment did not go
//  through, until when Pro stays and "Check the card". A Founding User sees "Free forever".
//  Restoring a purchase, a code and the subscription's page are in Settings › Help. Reads
//  PremiumManager only, never RevenueCat.
//

import SwiftUI

struct SettingsProCard: View {

    /// What the card says; the mockups draw each one.
    enum Standing: Equatable {
        case free
        case founder
        case subscriber(ProStatus?)
    }

    /// nil: the person's own.
    var shown: Standing?

    @Environment(PremiumManager.self) private var premium
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var showingPaywall = false

    var body: some View {
        Group {
            if isStacked {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    title
                    button(fullWidth: true)
                }
            } else {
                HStack(spacing: AppSpacing.md) {
                    title
                    button(fullWidth: false)
                        .fixedSize()
                }
            }
        }
        .padding(AppSpacing.lg)
        .background { aurora }
        // On the card, not on the button: buying takes the button away.
        .paywallSheet(isPresented: $showingPaywall, source: .settings)
    }

    /// The button goes under the text when the text needs the width: large type, and the longer
    /// line about a payment that did not go through.
    private var isStacked: Bool {
        dynamicTypeSize.isAccessibilitySize || hasBillingIssue
    }

    // MARK: - Pieces

    private var title: some View {
        HStack(spacing: AppSpacing.md) {
            Icon(
                hasBillingIssue ? "exclamationmark.triangle.fill" : "crown.fill",
                size: AppIconSize.xl,
                tint: .monochrome(hasBillingIssue ? AppColors.Status.warningText : AppColors.accent)
            )
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(verbatim: "Tenra Pro")
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.Text.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func button(fullWidth: Bool) -> some View {
        if standing == .free {
            DSButton(String(localized: "settings.pro.card.get"), size: .small, shape: .capsule, fullWidth: fullWidth) {
                showingPaywall = true
            }
            .accessibilityIdentifier("settings.pro.subscribe")
        } else if hasBillingIssue {
            DSButton(String(localized: "billingIssue.action"), size: .small, shape: .capsule, fullWidth: fullWidth) {
                openURL(ProStatus.paymentMethodURL)
            }
        } else if case .subscriber = standing, status?.plan != .lifetime {
            DSButton(
                String(localized: "settings.pro.card.manage"),
                appearance: .secondary,
                size: .small,
                shape: .capsule,
                fullWidth: fullWidth
            ) {
                openURL(premium.manageSubscriptionURL)
            }
        }
    }

    private var aurora: some View {
        AuroraBackground(intensity: SettingsProCardMetrics.auroraIntensity)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: - Status

    private var standing: Standing {
        if let shown { return shown }
        if premium.isSubscriber { return .subscriber(premium.proStatus) }
        return premium.isFounder ? .founder : .free
    }

    private var status: ProStatus? {
        guard case .subscriber(let status) = standing else { return nil }
        return status
    }

    private var hasBillingIssue: Bool { status?.billingIssue == true }

    private var subtitle: String? {
        switch standing {
        case .free: String(localized: "settings.pro.card.subtitle")
        case .founder: String(localized: "settings.pro.founder")
        case .subscriber: subscriptionSubtitle
        }
    }

    /// "Annual · Renews 12 Aug 2026" / "Monthly · Expires …" / "Payment failed, Pro works until
    /// …" / "Lifetime access".
    private var subscriptionSubtitle: String? {
        guard let status else { return nil }
        if status.plan == .lifetime {
            return String(localized: "settings.pro.plan.lifetime")
        }
        // Kept in one piece: the line wraps on a small iPhone, a date in two halves reads badly.
        let date = status.expirationDate.map {
            DateFormatters.day($0, includeYear: true, abbreviated: true)
                .replacingOccurrences(of: " ", with: "\u{00A0}")
        }
        if status.billingIssue {
            guard let date else { return String(localized: "settings.pro.status.billingIssue") }
            return String(format: String(localized: "settings.pro.card.billing"), date)
        }
        let planName: String
        switch status.plan {
        case .monthly:  planName = String(localized: "settings.pro.plan.monthly")
        case .annual:   planName = String(localized: "settings.pro.plan.annual")
        case .lifetime, .unknown: planName = "Pro"
        }
        guard let date else { return planName }
        let key = status.willRenew ? "settings.pro.status.renews" : "settings.pro.status.expires"
        return String(format: String(localized: String.LocalizationValue(key)), planName, date)
    }
}

extension PremiumManager {
    /// A subscription Apple renews: there is a page to change or cancel it on.
    var hasSubscriptionToManage: Bool {
        isSubscriber && proStatus?.plan != .lifetime
    }

    /// RevenueCat's per-customer management URL when known; Apple's subscriptions page otherwise.
    var manageSubscriptionURL: URL {
        proStatus?.managementURL ?? URL(string: "https://apps.apple.com/account/subscriptions")!
    }
}

private enum SettingsProCardMetrics {
    /// How strongly the aurora shows: soft enough for the card's text on it.
    static let auroraIntensity: Double = 0.55
}

// MARK: - Preview

#Preview {
    SettingsProCard()
        .screenPadding()
        .environment(PremiumManager.shared)
}
