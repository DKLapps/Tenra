//
//  SettingsHelpView.swift
//  Tenra
//
//  Settings › Help: Ten on how to do things in Tenra (a new chat, AssistantTopic.app; not where
//  the cloud is out of its region) and the support page; the Tenra Pro purchase (restore it,
//  redeem an offer code through StoreKit's sheet, or for a subscriber the subscription's page);
//  what support may ask for, the support ID and the diagnostics. Reads PremiumManager only,
//  never RevenueCat.
//

import StoreKit
import SwiftUI

struct SettingsHelpView: View {
    var showsTen = AssistantAvailability.isAvailable

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(PremiumManager.self) private var premium
    @AppStorage(AssistantRegion.outOfRegionKey) private var outOfRegionAt: Double = 0

    @State private var showingCodeRedemption = false
    @State private var isRestoring = false
    @State private var restoreOutcome: RestoreOutcome?
    @State private var didCopySupportID = false

    private enum RestoreOutcome {
        case nothingToRestore
        case failed
    }

    var body: some View {
        SettingsPage(title: String(localized: "settings.help.title")) {
            FormSection {
                if showsTen, !AssistantRegion.isOutOfRegion(markedAt: outOfRegionAt, now: Date()) {
                    UniversalRow(
                        String(localized: "settings.assistant.ask"),
                        icon: "questionmark.bubble",
                        accessory: .action {
                            HapticManager.light()
                            coordinator.ask(about: .app)
                        }
                    )
                }
                SettingsLinkRow(
                    title: String(localized: "settings.help.support"),
                    icon: "envelope",
                    url: TenraSite.support
                )
            }

            if !premium.isPro {
                FormSection(header: String(localized: "settings.help.purchase")) {
                    restoreRow
                    UniversalRow(
                        String(localized: "settings.pro.redeemCode"),
                        icon: "giftcard",
                        accessory: .action {
                            HapticManager.light()
                            showingCodeRedemption = true
                        }
                    )
                }
            } else if premium.hasSubscriptionToManage {
                FormSection(header: String(localized: "settings.help.purchase")) {
                    SettingsLinkRow(
                        title: String(localized: "settings.pro.manage"),
                        icon: "gearshape",
                        url: premium.manageSubscriptionURL
                    )
                }
            }

            FormSection(header: String(localized: "settings.help.forSupport")) {
                if let supportID = premium.appUserID {
                    supportIDRow(supportID)
                }
                // The launch health check and MetricKit's crash and hang reports, shareable. In
                // release builds too: that is where silent failures happen.
                UniversalRow(
                    String(localized: "settings.diagnostics"),
                    icon: "stethoscope",
                    accessory: .navigation { DiagnosticsView() }
                )
            }
        }
        // On the page, not on the purchase section: a code that unlocks Pro takes it away.
        .offerCodeRedemption(isPresented: $showingCodeRedemption) { result in
            guard case .success = result else { return }
            Task { await premium.syncAfterOfferCodeRedemption() }
        }
    }

    // MARK: - Purchase

    private var restoreRow: some View {
        UniversalRow(
            leadingIcon: .sfSymbol("arrow.clockwise", color: AppColors.accent, size: AppIconSize.lg),
            title: String(localized: "settings.pro.restore")
        ) {
            if isRestoring {
                ProgressView()
            } else if let restoreOutcome {
                Text(label(for: restoreOutcome))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(restoreOutcome == .failed ? AppColors.Status.negativeText : AppColors.Text.secondary)
            }
        }
        .actionRow { restorePurchases() }
        .buttonStyle(.plain)
        // The button around the row keeps its divider inset to itself: the icon and its space.
        .rowDividerInset(AppIconSize.lg + AppSpacing.md)
    }

    private func label(for outcome: RestoreOutcome) -> String {
        switch outcome {
        case .nothingToRestore: String(localized: "settings.pro.restore.none")
        case .failed:           String(localized: "settings.pro.restore.failed")
        }
    }

    private func restorePurchases() {
        guard !isRestoring else { return }
        HapticManager.light()
        isRestoring = true
        restoreOutcome = nil
        Task {
            do {
                try await premium.restorePurchases()
                // A restore that unlocked Pro takes this section away and turns the card on top
                // of Settings into the plan.
                if premium.isPro {
                    HapticManager.success()
                } else {
                    restoreOutcome = .nothingToRestore
                }
            } catch {
                restoreOutcome = .failed
            }
            isRestoring = false
        }
    }

    // MARK: - Support ID

    /// RevenueCat's app user ID. A tap copies it: people send it with a question about a
    /// purchase, and it finds them in the RevenueCat dashboard.
    private func supportIDRow(_ supportID: String) -> some View {
        Button {
            UIPasteboard.general.string = supportID
            HapticManager.success()
            withAnimation(AppAnimation.contentSpring) { didCopySupportID = true }
            Task {
                try? await Task.sleep(for: .seconds(2))
                withAnimation(AppAnimation.contentSpring) { didCopySupportID = false }
            }
        } label: {
            UniversalRow(
                leadingIcon: .sfSymbol("person.text.rectangle", color: AppColors.accent, size: AppIconSize.lg),
                title: String(localized: "settings.supportID")
            ) {
                HStack(spacing: AppSpacing.xs) {
                    Text(didCopySupportID
                         ? String(localized: "settings.supportID.copied")
                         : String(supportID.suffix(8)))
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                    Icon(didCopySupportID ? "checkmark" : "doc.on.doc", size: AppIconSize.sm)
                        .foregroundStyle(AppColors.Text.secondary)
                }
            }
            // The whole row copies, not only its text.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowDividerInset(AppIconSize.lg + AppSpacing.md)
    }
}

#Preview {
    NavigationStack {
        SettingsHelpView(showsTen: true)
    }
    .environment(AppCoordinator())
    .environment(PremiumManager.shared)
}
