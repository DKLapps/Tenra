//
//  MainTabView.swift
//  Tenra
//
//  Root tab bar using the iOS 26 Tab API: Home | Analytics | Finances and an action tab.
//
//  Where the assistant can run (its server set in Info.plist `TenraAssistantURL`, App Attest on
//  the device; docs/domains/assistant.md §7), the action tab is its mascot (Ten) and the
//  assistant is that tab's page; voice and import are reached from its field. "Ask Ten" on a
//  screen, a message Ten wrote on Home and a file opened in Tenra switch to it.
//
//  Elsewhere (Apple Music style): [+] animates the bar into "expanded" mode, Voice | Import |
//  [×], and [×] restores the original three tabs.
//

import SwiftUI
import WidgetKit

// MARK: - AppTab

/// All possible tab identifiers, including the action pseudo-tab.
enum AppTab: String, Hashable {
    case home
    case analytics
    case finances
    case voice
    case ocr
    /// The assistant's page, in the action tab's place where it can run.
    case assistant
    /// The action pseudo-tab — never "selected" in a navigation sense.
    case plusAction
}

// MARK: - TabBarMode

enum TabBarMode {
    case normal
    case expanded
}

// MARK: - MainTabView

struct MainTabView: View {

    // MARK: State

    @Environment(AppCoordinator.self) private var coordinator

    @State private var selectedTab: AppTab = .home
    @State private var tabBarMode: TabBarMode = .normal
    /// Remembers which "real" tab was active before expanding,
    /// so we can restore it when the user taps [×].
    @State private var previousTab: AppTab = .home
    /// The year review a link opened (`tenra://year-review`, AppCoordinator.pendingYearReview).
    @State private var linkedYearReview: YearReference?

    /// Stable, TabView-owned control of the tab bar's visibility. Pushed views
    /// (e.g. `TransactionAddModal`) toggle `isHidden` instead of relying on a
    /// transient `.toolbar(.hidden, for: .tabBar)` whose restore races the view's
    /// teardown. See `TabBarVisibility` for the full rationale.
    @State private var tabBarVisibility = TabBarVisibility()

    @Environment(\.scenePhase) private var scenePhase

    /// The assistant takes the action tab where it can answer: its server is set and the device
    /// passes App Attest, which the server asks of every turn. Elsewhere the tab keeps the
    /// Voice | Import mode, so neither is ever out of reach.
    private var assistantTakesActionTab: Bool {
        AssistantAvailability.isAvailable
    }

    /// Home screen UI state that must survive ContentView recreation.
    /// ContentView is destroyed when tab-bar mode toggles (conditional Tab declarations).
    /// Storing state here keeps it alive and passes it down via @Environment.
    @State private var homeState = HomePersistentState()

    // MARK: Tabs

    /// The action tab: the assistant's page where it can run; elsewhere "+", whose content is
    /// never displayed (the tap is intercepted in `onChange(of: selectedTab)`). The role is
    /// passed in so the body can pick `.prominent` on iOS 27 and fall back to `.search` on
    /// iOS 26.
    private func actionTab(role: TabRole) -> some TabContent<AppTab> {
        Tab(value: assistantTakesActionTab ? AppTab.assistant : AppTab.plusAction, role: role) {
            if assistantTakesActionTab {
                AssistantTab()
            } else {
                Color.clear.ignoresSafeArea()
            }
        } label: {
            if assistantTakesActionTab {
                CreatureTabLabel(title: String(localized: "tab.assistant"), body: coordinator.tenWardrobe.look)
            } else {
                PlusTabLabel(isExpanded: tabBarMode == .expanded)
            }
        }
    }

    // MARK: Body

    var body: some View {
        TabView(selection: $selectedTab) {
            if tabBarMode == .normal {
                // ── Normal mode tabs ──────────────────────────────────────

                Tab(
                    String(localized: "tab.home"),
                    symbol: "house",
                    value: AppTab.home
                ) {
                    HomeTab()
                        .environment(homeState)
                }

                Tab(
                    String(localized: "tab.analytics"),
                    symbol: "chart.bar",
                    value: AppTab.analytics
                ) {
                    AnalyticsTab()
                }

                Tab(
                    String(localized: "tab.finances"),
                    symbol: "wallet.bifold",
                    value: AppTab.finances
                ) {
                    FinancesTab()
                }
            } else {
                // ── Expanded mode tabs ────────────────────────────────────

                Tab(
                    String(localized: "tab.voice"),
                    symbol: "waveform",
                    value: AppTab.voice
                ) {
                    VoiceTab()
                }

                Tab(
                    String(localized: "tab.ocr"),
                    symbol: "doc.viewfinder",
                    value: AppTab.ocr
                ) {
                    OCRTab()
                }
            }

            // ── Action tab — visually separated from the navigation tabs ─────
            // iOS 27 has a role for exactly this (a creation action rather than a
            // destination); before that, `.search` was the only role that detached
            // a tab from the group, which is why it was used as a stand-in.
            #if compiler(>=6.4) // iOS 27 SDK (Xcode 27); Xcode 26 builds keep the iOS 26 path
            if #available(iOS 27, *) {
                actionTab(role: .prominent)
            } else {
                actionTab(role: .search)
            }
            #else
            actionTab(role: .search)
            #endif
        }
        // `.automatic` (not `.visible`) is the default so pushed views that hide
        // the bar via their own per-destination modifier (CloudBackupsView,
        // LinkPaymentsView, AccountActionView) keep working; only an explicit
        // `isHidden` forces `.hidden` from this stable owner.
        .toolbar(tabBarVisibility.isHidden ? .hidden : .automatic, for: .tabBar)
        // Instagram/Music-style: the tab bar collapses into a compact capsule on
        // scroll down and re-expands on scroll up, on every tab.
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(tabBarVisibility)
        // Ten in the look the person chose, on every screen (TenWardrobeStore); what is outside
        // these views reads DesignKitTheme.creature.
        .creatureBody(coordinator.tenWardrobe.look)
        .onChange(of: selectedTab) { _, new in
            handleTabSelection(new)
            if let screen = UsageScreen(tab: new) {
                UsageEvents.shared.reach(.firstScreen(screen))
            } else if new == .voice {
                UsageEvents.shared.count(.feature(.voice))
            }
        }
        // The counts go out 20 s after the app comes to the front, then every 5 minutes while
        // it stays there; going to the background sends them too (TenraApp).
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            try? await Task.sleep(for: .seconds(20))
            while !Task.isCancelled {
                await UsageEvents.shared.flush()
                try? await Task.sleep(for: .seconds(300))
            }
        }
        // Warm-launch path: notification arrives while the app is already running.
        // We update the coordinator; the .onChange(initial:) below switches the tab.
        .onReceive(
            NotificationCenter.default.publisher(for: .subscriptionNotificationTapped)
        ) { notification in
            guard let seriesId = notification.userInfo?["seriesId"] as? String else { return }
            coordinator.setPendingSubscription(seriesId: seriesId)
        }
        // Warm launch from Ten's evening reminder: the stash is this coordinator's to take.
        .onReceive(
            NotificationCenter.default.publisher(for: .spendingReminderTapped)
        ) { _ in
            takeReminderTap()
        }
        // Single source of truth for "switch to Finances tab when a deep-link is pending".
        // `initial: true` covers cold-launch: AppCoordinator.init() has already loaded the
        // stashed seriesId from AppDelegate by the time this view first appears.
        .onChange(of: coordinator.pendingSubscriptionSeriesId, initial: true) { _, new in
            guard new != nil else { return }
            if tabBarMode == .expanded {
                tabBarMode = .normal
            }
            selectedTab = .finances
            previousTab = .finances
        }
        // Insight signal notification tap → Analytics tab (audit 2026-07).
        .onReceive(
            NotificationCenter.default.publisher(for: .insightSignalNotificationTapped)
        ) { _ in
            if tabBarMode == .expanded {
                tabBarMode = .normal
            }
            selectedTab = .analytics
            previousTab = .analytics
            // Opening an insight / weekly digest is a positive moment to ask for a rating.
            RatingPromptService.shared.recordSuccessMoment()
        }
        // An App Intent that could not resolve a draft headlessly hands the
        // parsed operation over here. Deliberately NOT Pro-gated: logging a
        // single transaction by voice is free for everyone, the gate stays on
        // the Voice tab itself.
        .sheet(item: Binding(
            get: { IntentHandoff.shared.pendingOperation },
            set: { IntentHandoff.shared.pendingOperation = $0 }
        )) { operation in
            NavigationStack {
                VoiceInputConfirmationView(
                    transactionsViewModel: coordinator.transactionsViewModel,
                    accountsViewModel: coordinator.accountsViewModel,
                    categoriesViewModel: coordinator.categoriesViewModel,
                    parsedOperation: operation,
                    originalText: operation.note
                )
            }
            .softScrollEdges()
            .environment(coordinator.transactionStore)
        }
        // A tap on "check a payment" (WalletReviewNotifier): the Apple Pay payments saved
        // with a guess.
        .sheet(isPresented: Binding(
            get: { WalletCaptureStore.shared.isReviewRequested },
            set: { WalletCaptureStore.shared.isReviewRequested = $0 }
        )) {
            NavigationStack {
                WalletReviewView(
                    transactionsViewModel: coordinator.transactionsViewModel,
                    categoriesViewModel: coordinator.categoriesViewModel,
                    accountsViewModel: coordinator.accountsViewModel
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(String(localized: "button.close"), symbol: "xmark") {
                            WalletCaptureStore.shared.isReviewRequested = false
                        }
                    }
                }
            }
            .softScrollEdges()
            .environment(coordinator.transactionStore)
        }
        // Ten writes first about tomorrow's charges whenever the app comes to the front.
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            // The app's usage counts (UsageEvents, plan-sales §4): the screen it opens on, a
            // widget on the phone (the open and the return days are TenraApp's, onboarding too).
            if let screen = UsageScreen(tab: selectedTab) { UsageEvents.shared.reach(.firstScreen(screen)) }
            Task {
                if let widgets = try? await WidgetCenter.shared.currentConfigurations(), !widgets.isEmpty {
                    UsageEvents.shared.reach(.widgetOn)
                }
            }
            coordinator.refreshAssistantInbox()
            // A goal's reached date, kept even when its screen was not open (GoalStore), then
            // what Ten's wardrobe has earned (a holiday, the streak, the goals).
            Task {
                await coordinator.goalStore.refreshAllReached()
                await coordinator.refreshTenWardrobe()
            }
            // What Ten celebrates on his own: last month inside the budgets, the first capture.
            TenMoments.shared.checkNoticed(coordinator: coordinator)
            // The next statement reminders, scheduled ahead (StatementImportReminder).
            Task { await StatementImportReminder.reschedule() }
            // Ten's evening reminders start over from today (SpendingReminder).
            SpendingReminder.noteAppOpened()
            // A reminder tapped while a background intent kept this coordinator alive.
            takeReminderTap()
            // Apple Pay payments that waited for an exchange rate (LogWalletPaymentIntent).
            if !WalletCaptureStore.shared.pending.isEmpty {
                Task { await WalletPaymentRecorder.recordPending(services: IntentServices(coordinator: coordinator)) }
            }
            // Sides of transfers between own accounts from bank notifications, paired.
            if !WalletCaptureStore.shared.transferSides.isEmpty {
                Task { await OwnTransferRecorder.recordPairs(services: IntentServices(coordinator: coordinator)) }
            }
            // What the automations matched while only the fast path was loaded.
            Task { await mergeCapturedCharges() }
            // Merchant logos, looked up once each: Apple Pay merchants, then the history's
            // frequent ones (on device only), once the full load has the history.
            let store = coordinator.transactionStore
            Task {
                await MerchantLogoResolver.resolvePending(
                    history: store.hasCompletedInitialLoad ? store.transactions : []
                )
            }
        }
        // The same once the full load lands, for a launch that started from the background.
        .onChange(of: coordinator.isFullyInitialized) { _, ready in
            guard ready else { return }
            Task { await mergeCapturedCharges() }
        }
        // A file opened in Tenra from another app goes to the assistant, which attaches it;
        // without the assistant a PDF (a statement or a receipt) opens in the import tab.
        .onChange(of: coordinator.pendingAttachment, initial: true) { _, url in
            guard let url else { return }
            if assistantTakesActionTab {
                openAssistant()
            } else if url.pathExtension.lowercased() == "pdf" {
                openImport()
            }
        }
        // Onboarding's "Read a bank statement": the assistant opens its file picker
        // (AssistantAttachmentSources takes the request); without the assistant, the import tab.
        .onChange(of: coordinator.pendingStatementPick, initial: true) { _, wanted in
            guard wanted else { return }
            if assistantTakesActionTab {
                openAssistant()
            } else {
                _ = coordinator.consumePendingStatementPick()
                openImport()
            }
        }
        // A widget's category or Control Center's "Log an expense" (tenra://add): the add
        // form on Home for a category (ContentView takes it), else the assistant.
        .onChange(of: coordinator.pendingQuickAdd, initial: true) { _, request in
            guard let request else { return }
            if request.category == nil, assistantTakesActionTab {
                _ = coordinator.consumePendingQuickAdd()
                openAssistant()
            } else {
                if tabBarMode == .expanded { tabBarMode = .normal }
                selectedTab = .home
                previousTab = .home
            }
        }
        // The App Store's in-app event "Your year in Tenra" (tenra://year-review): the year
        // review over the whole app, whatever tab is open.
        .onChange(of: coordinator.pendingYearReview, initial: true) { _, year in
            guard year != nil else { return }
            linkedYearReview = coordinator.consumePendingYearReview().map(YearReference.init)
        }
        .fullScreenCover(item: $linkedYearReview) { reference in
            YearReviewScreen(year: reference.id)
        }
        // "Ask Ten" on a screen (an account, a deposit, a loan, a subscription, a category, an
        // insight, …): the assistant's tab, which opens a new chat about it (AssistantView).
        .onChange(of: coordinator.assistantTopic) { _, topic in
            if topic != nil { openAssistant() }
        }
        // "Go through it" on a message Ten wrote, on Home.
        .onChange(of: coordinator.pendingNotice) { _, notice in
            if notice != nil { openAssistant() }
        }
        // A one-tap action on a message Ten wrote ("Pause"): the draft opens in Ten's chat.
        .onChange(of: coordinator.pendingNoticeAction) { _, notice in
            if notice != nil { openAssistant() }
        }
        // The eye button on Home: every amount below (tabs, pushed screens, sheets) draws
        // "•••• ₸" while it is on. Outermost, so the sheets above get it too.
        .amountsHidden(coordinator.transactionsViewModel.appSettings.hidesAmounts)
        // The first day of the week (Settings › Dates and amounts) for every DatePicker and calendar
        // below, the sheets above included. Outermost for them.
        .environment(\.calendar, appCalendar)
    }

    /// `AppCalendar.current`, read again whenever the formats change.
    private var appCalendar: Calendar {
        _ = coordinator.formatSettings.version
        return AppCalendar.current
    }

    // MARK: - Tap Handling

    private func handleTabSelection(_ tab: AppTab) {
        guard tab == .plusAction else {
            // Regular navigation tap — remember it for restore
            if tabBarMode == .normal {
                previousTab = tab
            }
            return
        }

        // User tapped the action tab: + / × (the assistant's tab is a page of its own)
        HapticManager.light()

        withAnimation(AppAnimation.contentSpring) {
            if tabBarMode == .normal {
                tabBarMode = .expanded
                selectedTab = .voice          // Default expanded selection
            } else {
                tabBarMode = .normal
                selectedTab = previousTab     // Restore previous tab
            }
        }
    }

    /// Real subscription charges into their planned charges, and an expense and an income of two
    /// banks into one transfer, as the automations found them while only the fast path was
    /// loaded (SubscriptionChargeLinker, OwnTransferMerger). Both wait for the full load.
    private func mergeCapturedCharges() async {
        let store = coordinator.transactionStore
        guard store.hasCompletedInitialLoad else { return }
        await SubscriptionChargeLinker.applyPending(store: store)
        await OwnTransferMerger.mergePending(store: store)
    }

    /// A tapped spending reminder (AppDelegate's stash): the way to record an expense.
    private func takeReminderTap() {
        guard AppCoordinator.takeLaunchQuickAdd() != nil,
              let url = URL(string: "\(AppCoordinator.urlScheme)://add") else { return }
        coordinator.handleDeepLink(url)
    }

    /// Switches to the assistant's page; the tab the person was on keeps its place.
    private func openAssistant() {
        guard assistantTakesActionTab else { return }
        if tabBarMode == .expanded { tabBarMode = .normal }
        selectedTab = .assistant
    }

    /// The action tab's Import page, where a handed-over PDF is read (OCRTab).
    private func openImport() {
        withAnimation(AppAnimation.contentSpring) {
            tabBarMode = .expanded
            selectedTab = .ocr
        }
    }
}

// MARK: - Preview

#Preview {
    let coordinator = AppCoordinator()
    MainTabView()
        .environment(TimeFilterManager())
        .environment(coordinator)
        // Settings › Dates and amounts reads it (TenraApp puts it in the environment).
        .environment(coordinator.formatSettings)
}
