//
//  AssistantNoticeCard.swift
//  Tenra
//
//  A message Ten wrote first (AssistantInbox): an adapter over DesignKit's NoticeCard (4.14.0),
//  the mascot in the message's mood at the card's picture size (NoticeCardMetrics, 5.2.0), its
//  title and text, "Go through it" (a question to the assistant, which spends a free answer)
//  and a button that hides it. Ten perks up once at a message it has not shown before. Shown
//  on Home while unread (AssistantNoticesSection), never in the chat.
//

import SwiftUI

struct AssistantNoticeCard: View {
    let notice: AssistantNotice
    let onAsk: () -> Void
    let onHide: () -> Void
    /// The one-tap action beside "Go through it" (AssistantNoticeAction), when the message has
    /// one: its title, and what the tap does.
    var quickTitle: String? = nil
    var onQuick: (() -> Void)? = nil

    @Environment(\.amountsHidden) private var amountsHidden

    /// The last message Ten perked up at, so it does it once per message.
    @AppStorage("assistant.notice.perked") private var perkedNotice = ""
    @State private var perks = 0

    var body: some View {
        NoticeCard(
            title: notice.title,
            message: amountsHidden ? (notice.hiddenBody ?? notice.body) : notice.body,
            // The setup message opens the Wallet guide, an asset's a new valuation, the year's
            // its review; the rest ask Ten.
            actionTitle: actionTitle,
            actionSystemImage: actionSystemImage,
            action: onAsk,
            secondaryActionTitle: quickTitle,
            secondaryAction: onQuick,
            hideLabel: String(localized: "assistant.notice.hide"),
            onHide: onHide
        ) {
            ParticleCreature(mood: notice.mood.creatureMood, style: .compact)
                .creatureGesture(.perk, trigger: perks)
                .frame(width: NoticeCardMetrics.leadingSize, height: NoticeCardMetrics.leadingSize)
                .accessibilityHidden(true)
        }
        // A gesture plays when its trigger changes, never on appear: a moment after the card
        // settles.
        .task(id: notice.id) {
            guard perkedNotice != notice.id else { return }
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            perkedNotice = notice.id
            perks += 1
        }
    }
}

/// "Ten writes" on Home: the newest message Ten wrote that is not read, and how many wait
/// behind it. "Go through it" opens the assistant's tab, which asks the message's question
/// (AppCoordinator.goThrough); the setup message opens the Wallet guide and an asset's the
/// valuation sheet instead. "Hide" shows the next one. Nothing where the assistant does not run.
struct AssistantNoticesSection: View {
    @Environment(AppCoordinator.self) private var coordinator
    private let inbox = AssistantInbox.shared
    @State private var showingWalletGuide = false
    /// The asset an out-of-date message asked to value.
    @State private var valuingAsset: Asset?
    /// The loan a "loan without an asset" message asked to add an asset for.
    @State private var assetLoanId: String?
    @State private var showingAssetPaywall = false
    @State private var paywallLoanId: String?
    /// The year whose review the message opened.
    @State private var reviewYear: YearReference?

    var body: some View {
        // A message about a subscription, a debt or a goal deleted since is not shown; the next
        // refresh drops it (AppCoordinator.refreshAssistantInbox).
        let subjects = coordinator.assistantNoticeSubjects
        let unread = inbox.unread.filter { subjects?.contains($0) ?? true }
        // The animation sits outside the conditional, so the section fades in and out (the
        // last one hidden) instead of making Home jump.
        Group {
            if AssistantAvailability.isAvailable, let notice = unread.first {
                section(notice: notice, count: unread.count)
                    .transition(.opacity)
            }
        }
        .animation(AppAnimation.smooth, value: unread.first?.id)
        // On the group, not the section: the setup message is read (gone) once its guide opens.
        .sheet(isPresented: $showingWalletGuide) {
            NavigationStack { WalletSetupGuideView(isSheet: true) }
        }
        .sheet(item: Binding(
            get: { assetLoanId.map(LoanReference.init) },
            set: { assetLoanId = $0?.id }
        )) { reference in
            let store = coordinator.transactionStore
            AssetEditView(
                asset: nil,
                loanAccounts: store.accounts.filter { $0.loanInfo != nil },
                baseCurrency: coordinator.transactionsViewModel.appSettings.baseCurrency,
                linkOptions: AssetLinkOptions.make(store: store, assets: coordinator.assetStore, excluding: nil),
                initialLoanAccountId: reference.id
            ) { asset in
                Task { await coordinator.assetStore.add(asset) }
            }
        }
        // Past the free assets adding one is Tenra Pro: after unlocking it, the form opens.
        .paywallSheet(isPresented: $showingAssetPaywall, source: .assetAdd, onUnlocked: {
            assetLoanId = paywallLoanId
        })
        .fullScreenCover(item: $reviewYear) { reference in
            YearReviewScreen(year: reference.id)
        }
        .sheet(item: $valuingAsset) { asset in
            let assetStore = coordinator.assetStore
            MoneyEntrySheet(
                title: asset.name,
                icon: asset.displayIcon,
                subtitle: String(localized: "asset.valuationHint"),
                currency: asset.currency,
                appSettings: coordinator.transactionsViewModel.appSettings,
                suggestedAmount: assetStore.summary(for: asset).value
            ) { amount, date, note in
                Task {
                    await assetStore.addValuation(AssetValuation(date: date, value: amount, source: .manual, note: note), to: asset.id)
                }
            }
        }
    }

    private func section(notice: AssistantNotice, count: Int) -> some View {
        let title = String(localized: "assistant.notice.title")
        // The header 12 pt above the card, as a `FormSection`'s (DesignKit 8.6.0).
        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(count > 1 ? "\(title) · \(count)" : title)
            AssistantNoticeCard(
                notice: notice,
                onAsk: {
                    HapticManager.light()
                    UsageEvents.shared.count(.ten(.noticeOpened))
                    if notice.kind == .setup {
                        inbox.markRead(notice.id)
                        showingWalletGuide = true
                    } else if notice.kind == .asset {
                        inbox.markRead(notice.id)
                        valuingAsset = notice.subjectId.flatMap(coordinator.assetStore.asset(id:))
                    } else if notice.kind == .yearReview {
                        inbox.markRead(notice.id)
                        reviewYear = notice.subjectId.flatMap(Int.init).map(YearReference.init)
                    } else if notice.kind == .loanAsset {
                        inbox.markRead(notice.id)
                        if FreeLimit.assets.allowsAnother(kept: coordinator.assetStore.held.count, isPro: PremiumManager.shared.isPro) {
                            assetLoanId = notice.subjectId
                        } else {
                            paywallLoanId = notice.subjectId
                            showingAssetPaywall = true
                        }
                    } else {
                        // The feedback message too: its talk is in Ten's chat (AssistantView).
                        coordinator.goThrough(notice)
                    }
                },
                onHide: {
                    UsageEvents.shared.count(.ten(.noticeHidden))
                    inbox.markRead(notice.id)
                },
                // What the person can do about it at once: the phone drafts it, Ten's chat
                // shows the draft to confirm.
                quickTitle: AssistantNoticeAction.title(for: notice),
                onQuick: AssistantNoticeAction.title(for: notice) == nil ? nil : {
                    HapticManager.light()
                    coordinator.act(on: notice)
                }
            )
            .id(notice.id)
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .screenPadding()
    }
}

/// A loan id as a sheet's item.
struct LoanReference: Identifiable {
    let id: String
}

/// A year as a full-screen cover's item.
struct YearReference: Identifiable {
    let id: Int
}

extension AssistantNoticeCard {
    private var actionTitle: String {
        switch notice.kind {
        case .setup: String(localized: "home.autoCapture.action")
        case .asset: String(localized: "asset.updateValue")
        case .loanAsset: String(localized: "loan.asset.add")
        case .feedback: String(localized: "feedback.notice.action")
        case .yearReview: String(localized: "yearReview.notice.action")
        case .januaryPlan: String(localized: "januaryPlan.notice.action")
        default: String(localized: "assistant.notice.goThrough")
        }
    }

    private var actionSystemImage: String {
        switch notice.kind {
        case .setup: "wave.3.right"
        case .asset: "chart.line.uptrend.xyaxis"
        case .loanAsset: "house"
        case .feedback: "square.and.pencil"
        case .yearReview: "gift"
        case .januaryPlan: "calendar"
        case .budgetMonth: "checkmark.seal"
        default: "sparkles"
        }
    }
}

extension AssistantNotice.Mood {
    var creatureMood: ParticleCreature.Mood {
        switch self {
        case .idle: .idle
        case .happy: .happy
        case .concerned: .worried
        case .celebrate: .celebrating
        case .surprised: .surprised
        case .proud: .proud
        }
    }
}
