//
//  ContentView.swift
//  Tenra
//
//  Home screen - main entry point of the app
//  Refactored: 2026-02-01 - Full rebuild with SRP, optimized state management, and component extraction
//

import SwiftUI
import ImageIO

// MARK: - HomeDestination

enum HomeDestination: Hashable {
    case history
    /// Settings: a page of Home's stack (the gear), not a sheet.
    case settings
}

// MARK: - ContentView (Home Screen)

/// Main home screen displaying accounts, analytics, subscriptions, and quick actions
/// Single responsibility: Home screen UI orchestration
struct ContentView: View {
    // MARK: - Environment (Modern @Observable with @Environment)
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(TimeFilterManager.self) private var timeFilterManager
    /// Persistent UI state injected from MainTabView — survives tab-bar reconstruction.
    @Environment(HomePersistentState.self) private var homeState
    @Environment(\.surfaceStyle) private var surfaceStyle

    // MARK: - State
    @State private var navigationPath = NavigationPath()
    @Namespace private var accountNamespace
    @State private var showingTimeFilter = false
    @State private var showingAddAccount = false
    /// The first launch's hint on the categories (showCategoryHintIfNeeded), DesignKit's
    /// spotlight: the rest of Home dims, the grid stays lit with the message beside it.
    @State private var categoryHint: FeatureTourState.Hint?
    /// A category to open the add form for: a widget's (AppCoordinator.pendingQuickAdd) or one
    /// picked on Ten's first-entry card.
    @State private var quickAddCategory: ExternalCategory?
    /// The auto-capture card's ✕: hidden for good.
    @AppStorage(AutoCaptureSetupCard.hiddenKey) private var autoCaptureCardHidden = false
    /// Ten's first-entry card's ✕: hidden for good.
    @AppStorage(FirstEntryCard.hiddenKey) private var firstEntryCardHidden = false
    /// Ten's offer of the evening reminder, answered or not (SpendingReminder).
    @AppStorage(SpendingReminder.offerKey) private var reminderOffer = SpendingReminder.OfferState.notAsked.rawValue
    @AppStorage(SpendingReminder.enabledKey) private var reminderOn = false
    @State private var showingWalletGuide = false
    /// The iCloud ask answered now: CloudSyncViewModel keeps the answer in UserDefaults, which
    /// a view does not observe.
    @State private var iCloudAskAnswered = false
    /// Ten's trial offer, tapped or hidden (TrialOfferCard).
    @AppStorage(TrialOfferCard.doneKey) private var trialOfferDone = false
    @AppStorage(BillingIssueCard.hiddenKey) private var billingIssueHidden = 0.0
    @Environment(\.openURL) private var openURL
    @State private var showingTrialPaywall = false
    /// Recurring income an earlier version saved as expenses (IncomeRepairCard).
    @State private var hasIncomeToRepair = false
    @AppStorage(IncomeRepairCard.hiddenKey) private var incomeRepairHidden = false
    @State private var showingIncomeRepair = false
    /// The shared manager, not `@Environment`: Home's previews would need it injected.
    private var premium: PremiumManager { .shared }

    // MARK: - Summary Trigger
    // Equatable snapshot of every input that drives the summary card.
    // .task(id: summaryTrigger) restarts automatically whenever this changes.
    private struct SummaryTrigger: Equatable {
        // mutationVersion (not transactionsCount): bumps on EVERY add/update/delete,
        // including in-place edits (amount/type/category) that keep the count constant.
        // Keying on count left the summary card stale after an edit until restart
        // (cache audit #2).
        let txVersion: Int
        // The actual filter date bounds — NOT displayName. A relative preset like
        // .thisMonth keeps the same displayName across a month boundary, so keying on
        // the name would leave the summary on last month after the date rolls over
        // (the bounds change but the name doesn't). Bounds capture both preset switches
        // and the new-month refresh in TimeFilterManager.refreshRelativePresetIfNeeded().
        let filterStart: Date
        let filterEnd: Date
        let isImporting: Bool
        let isFullyInitialized: Bool
        let ratesVersion: Int   // bumps when CurrencyConverter.prewarm lands fresh rates
        let baseCurrency: String // re-denominates all totals when the user switches base
        let counted: CountedMoney // the accounts outside the total balance: their money does not count
    }
    private var summaryTrigger: SummaryTrigger {
        // mutationVersion is @ObservationIgnored, so touch the observable transactions
        // array to make `body` re-evaluate on in-place edits (which don't change count).
        // The expensive recompute is still gated by the .task(id:) value diff below, and
        // skipped entirely while importing.
        _ = transactionStore.transactions.count
        let range = timeFilterManager.currentFilter.dateRange()
        return SummaryTrigger(
            txVersion: transactionStore.mutationVersion,
            filterStart: range.start,
            filterEnd: range.end,
            isImporting: transactionStore.isImporting,
            isFullyInitialized: coordinator.isFullyInitialized,
            ratesVersion: transactionStore.currencyRatesVersion,
            baseCurrency: viewModel.appSettings.baseCurrency,
            counted: CountedMoney(accounts: transactionStore.accounts)
        )
    }

    // Thread-safe because it is only accessed from @MainActor context (.task body).
    @MainActor
    private static let summaryDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = .current
        return df
    }()

    // MARK: - Computed ViewModels (from coordinator)
    private var viewModel: TransactionsViewModel {
        coordinator.transactionsViewModel
    }
    private var accountsViewModel: AccountsViewModel {
        coordinator.accountsViewModel
    }
    private var categoriesViewModel: CategoriesViewModel {
        coordinator.categoriesViewModel
    }
    private var transactionStore: TransactionStore {
        coordinator.transactionStore
    }

    // MARK: - Body
    var body: some View {
        NavigationStack(path: $navigationPath) {
            mainContent
                // Over a gradient or a wallpaper the cards let the picture through: frosted in
                // an app of grey cards, glass in one of glass; on the plain page they keep the
                // app's surface.
                .surfaceStyle(viewModel.appSettings.homeBackgroundMode == .none
                    ? surfaceStyle
                    : (surfaceStyle == .glass ? .glass : .frosted))
            // A new date or amount format (Settings › Formats) rebuilds the root, not the
            // stack: the pages open over it (Settings, Formats) stay.
            .id(coordinator.formatSettings.version)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: HomeDestination.self) { dest in
                switch dest {
                case .history:
                    historyDestination
                case .settings:
                    settingsDestination
                }
            }
            .navigationDestination(for: Account.self) { account in
                AccountActionView(
                    transactionsViewModel: viewModel,
                    accountsViewModel: accountsViewModel,
                    account: account,
                    namespace: accountNamespace,
                    categoriesViewModel: categoriesViewModel
                )
                .environment(timeFilterManager)
                // No zoom out of the account's card: a zoom closes by a swipe from anywhere, and a
                // miss beside the account cards lost the typed amount.
            }
            .background { homeBackground }
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingTimeFilter) { timeFilterSheet }
            .sheet(isPresented: $showingAddAccount) { addAccountSheet }
            .sheet(isPresented: $showingWalletGuide) {
                NavigationStack { WalletSetupGuideView(isSheet: true) }
            }
            .sheet(isPresented: $showingIncomeRepair) { IncomeRepairView() }
            .paywallSheet(isPresented: $showingTrialPaywall, source: .trialOffer)
            .task {
                // initializeFastPath() ran in TenraApp before the coordinator was
                // published, so accounts + categories are already in place. Only the
                // full initialize() — which loads all 19k transactions and warms FRC —
                // still needs to run here.
                await coordinator.initialize()
                // A failed load swaps in the blocking error screen (TenraApp): don't back up
                // or prompt over it.
                guard coordinator.startupFailure == nil else { return }
                // Quiet (provisional) permission so the default-ON weekly digest and
                // insight signals are actually delivered. Shows no system prompt.
                await NotificationPermissionManager.shared.requestProvisionalIfUndetermined()
                // Weekly automatic backup; a no-op unless the newest backup is a week old.
                await coordinator.cloudSyncViewModel.runAutomaticBackupIfDue(
                    transactionCount: coordinator.transactionStore.transactions.count,
                    accountCount: coordinator.transactionStore.accounts.count,
                    categoryCount: coordinator.transactionStore.categories.count
                )
                // The widgets get today's figures once the history is loaded.
                await WidgetSnapshotBuilder.refresh(coordinator: coordinator)
            }
            // A widget's category (tenra://add?category=…): back to Home's root, then the
            // add form for it. Without a category MainTabView opened the assistant, or Home
            // where it does not run.
            .onChange(of: coordinator.pendingQuickAdd, initial: true) { _, request in
                // A request without a category is the assistant's (MainTabView takes it).
                guard let request, request.category != nil || !AssistantAvailability.isAvailable else { return }
                _ = coordinator.consumePendingQuickAdd()
                navigationPath = NavigationPath()
                quickAddCategory = request.category.map { ExternalCategory(name: $0, source: .quick) }
            }
            // Reactive summary
            // Fires whenever transactions count, active filter, import state, or
            // initialization state changes. SwiftUI cancels the previous task and
            // starts a new one automatically — no manual task tracking needed.
            .task(id: summaryTrigger) {
                guard !transactionStore.isImporting else { return }
                // Debounce rapid count changes during initial data load.
                // When isFullyInitialized flips true the trigger fires immediately
                // (skip sleep so the summary card is ready the moment skeleton lifts).
                if !coordinator.isFullyInitialized {
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled else { return }
                }
                if coordinator.isFullyInitialized, !incomeRepairHidden {
                    let found = !transactionStore.incomeSavedAsExpense().isEmpty
                    if found != hasIncomeToRepair {
                        withAnimation(AppAnimation.smooth) { hasIncomeToRepair = found }
                    }
                }
                // Capture Sendable value-type snapshots on @MainActor before leaving.
                let ledger       = transactionStore.transactions
                let counted      = CountedMoney(accounts: transactionStore.accounts)
                let filterRange  = timeFilterManager.currentFilter.dateRange()
                let filterStart  = filterRange.start
                let filterEnd    = filterRange.end
                let currency     = viewModel.appSettings.baseCurrency

                // Both summary and category weights are computed in one Task.detached so the
                // transactions array is iterated only twice on the same background thread.
                let (summary, categoryWeights) = await Task.detached(priority: .userInitiated) {
                    let snapshot = counted.transactions(ledger)
                    let s = SummaryCalculator.compute(
                        transactions: snapshot,
                        filterStart: filterStart,
                        filterEnd: filterEnd,
                        baseCurrency: currency
                    )
                    let w = SummaryCalculator.computeTopExpenseWeights(
                        transactions: snapshot,
                        filterStart: filterStart,
                        filterEnd: filterEnd,
                        baseCurrency: currency
                    )
                    return (s, w)
                }.value

                guard !Task.isCancelled else { return }
                homeState.cachedSummary = summary
                homeState.cachedCategoryWeights = categoryWeights
            }
            // Reactive wallpaper
            // Fires when wallpaperImageName changes. Skips re-appear when the image
            // for the current name is already loaded in homeState.
            .task(id: viewModel.appSettings.wallpaperImageName) {
                let targetName = viewModel.appSettings.wallpaperImageName
                // Same name already loaded → nothing to do (handles back-navigation).
                guard homeState.wallpaperImageName != targetName else { return }
                homeState.wallpaperImage = nil
                homeState.wallpaperImageName = nil
                guard let name = targetName else { return }

                let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene
                let screenSize  = windowScene?.screen.bounds.size ?? CGSize(width: 390, height: 844)
                let scale       = windowScene?.screen.scale ?? 3.0
                let fileURL     = FileManager.default
                    .urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent(name)
                guard FileManager.default.fileExists(atPath: fileURL.path) else { return }

                let image = await Task.detached(priority: .userInitiated) {
                    ContentView.downsampleWallpaper(at: fileURL, screenSize: screenSize, scale: scale)
                }.value

                guard !Task.isCancelled else { return }
                homeState.wallpaperImage     = image
                homeState.wallpaperImageName = name
            }
        }
        .softScrollEdges()
    }

    // MARK: - Main Content
    @ViewBuilder
    private var mainContent: some View {
        scrollContent
            .spotlight($categoryHint, message: { _ in String(localized: "home.hint.categories") })
            .onDisappear { categoryHint = nil }
            .usageHint(categoryHint)
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: AppSpacing.lg) {
                // accountsSection + categoriesSection render unconditionally: the fast
                // path completes before the coordinator is published (see TenraApp.swift),
                // so accounts/categories are always available by the time this body runs.
                // historyNavigationLink still depends on the full load — the summary
                // card it shows needs all transactions counted/converted.
                accountsSection
                // What Ten wrote first: here, not in the chat.
                AssistantNoticesSection()
                firstEntryCard
                if coordinator.isFullyInitialized {
                    historyNavigationLink
                        .transition(.opacity)
                }
                if hasIncomeToRepair, !incomeRepairHidden {
                    IncomeRepairCard(
                        onShow: { showingIncomeRepair = true },
                        onHide: { withAnimation(AppAnimation.smooth) { incomeRepairHidden = true } }
                    )
                    .screenPadding()
                    .transition(.opacity)
                }
                setupCards
                categoriesSection
                errorSection
            }
            .padding(.vertical, AppSpacing.md)
            // Single keyed animation drives the one remaining reveal (history link).
            .animation(
                AppAnimation.contentRevealAnimation,
                value: coordinator.isFullyInitialized
            )
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var accountsSection: some View {
        let nonLoanAccounts = accountsViewModel.accounts.filter { !$0.isLoan }
        if nonLoanAccounts.isEmpty {
            EmptyCard(
                sectionTitle: String(localized: "accounts.title"),
                emptyTitle: String(localized: "emptyState.noAccounts"),
                action: { showingAddAccount = true }
            )
            .screenPadding()
        } else {
            AccountsCarousel(
                accounts: nonLoanAccounts,
                balanceCoordinator: coordinator.balanceCoordinator,
                namespace: accountNamespace
            )
        }
    }

    /// What Ten's first-entry card offers; empty when it does not show (FirstEntryCard.choices),
    /// before the full load too: the records are not counted yet.
    private var firstEntryChoices: [CustomCategory] {
        // The categories are read last, so Home follows them only for someone without records.
        guard coordinator.isFullyInitialized, transactionStore.transactionsCount == 0, !firstEntryCardHidden else { return [] }
        return FirstEntryCard.choices(
            from: categoriesViewModel.customCategories,
            recordCount: transactionStore.transactionsCount,
            hidden: firstEntryCardHidden
        )
    }

    @ViewBuilder
    private var firstEntryCard: some View {
        let choices = firstEntryChoices
        if !choices.isEmpty {
            FirstEntryCard(
                categories: choices,
                showsHeader: !AssistantAvailability.isAvailable || AssistantInbox.shared.unread.isEmpty,
                onPick: { quickAddCategory = ExternalCategory(name: $0.name, source: .card) },
                onHide: { withAnimation(AppAnimation.smooth) { firstEntryCardHidden = true } }
            )
            .screenPadding()
            .transition(.opacity)
        }
    }

    private var historyNavigationLink: some View {
        NavigationLink(value: HomeDestination.history) {
            TransactionsSummaryCard(
                summary: homeState.cachedSummary,
                currency: viewModel.appSettings.baseCurrency,
                // Use the Observable count mirror so this navlink doesn't subscribe
                // to the full transactions array (any tx mutation would otherwise
                // dirty the entire summary navlink).
                isEmpty: transactionStore.transactionsCount == 0
            )
        }
        .buttonStyle(.bounce)
        .accessibilityIdentifier("home.historyLink")
        .screenPadding()
    }

    /// Under the history card: a payment for Pro that did not go through, Ten's offer of the evening reminder once there is a record, the
    /// one-time iCloud ask for an older install, and the auto-capture card until an automation
    /// records its first payment. "For today" is on Analytics (DailyAllowanceLink).
    @ViewBuilder
    private var setupCards: some View {
        let showsReminderOffer = SpendingReminder.shouldOffer(
            hasRecords: coordinator.transactionStore.transactionsCount > 0, offer: reminderOffer, enabled: reminderOn
        )
        let showsICloudAsk = !iCloudAskAnswered && coordinator.cloudSyncViewModel.shouldAskForICloud
        // One thing at a time: Ten's first-entry card comes before it.
        let showsAutoCapture = !autoCaptureCardHidden && !WalletCaptureStore.shared.hasEverCaptured && firstEntryChoices.isEmpty
        let showsTrialOffer = premium.trialOfferDue(
            transactionCount: coordinator.transactionStore.transactionsCount, done: trialOfferDone
        )
        let unpaidUntil = BillingIssueCard.shownUntil(premium.proStatus, hidden: billingIssueHidden)
        if coordinator.isFullyInitialized, unpaidUntil != nil || showsReminderOffer || showsICloudAsk || showsAutoCapture || showsTrialOffer {
            VStack(spacing: AppSpacing.lg) {
                if let unpaidUntil {
                    BillingIssueCard(
                        proUntil: unpaidUntil,
                        onCheck: { openURL(ProStatus.paymentMethodURL) },
                        onHide: {
                            withAnimation(AppAnimation.smooth) { billingIssueHidden = unpaidUntil.timeIntervalSince1970 }
                        }
                    )
                }
                if showsTrialOffer {
                    TrialOfferCard(
                        onTry: {
                            showingTrialPaywall = true
                            withAnimation(AppAnimation.smooth) { trialOfferDone = true }
                        },
                        onHide: { withAnimation(AppAnimation.smooth) { trialOfferDone = true } }
                    )
                }
                if showsReminderOffer {
                    SpendingReminderOfferCard(
                        onAccept: {
                            withAnimation(AppAnimation.smooth) { reminderOffer = SpendingReminder.OfferState.accepted.rawValue }
                            Task { await SpendingReminder.acceptOffer() }
                        },
                        onDecline: {
                            withAnimation(AppAnimation.smooth) { reminderOffer = SpendingReminder.OfferState.declined.rawValue }
                            SpendingReminder.declineOffer()
                        }
                    )
                }
                if showsICloudAsk {
                    ICloudBackupAskCard(
                        onTurnOn: { answerICloudAsk(enable: true) },
                        onHide: { answerICloudAsk(enable: false) }
                    )
                }
                if showsAutoCapture {
                    AutoCaptureSetupCard(
                        onSetUp: { showingWalletGuide = true },
                        onHide: { withAnimation(AppAnimation.smooth) { autoCaptureCardHidden = true } }
                    )
                }
            }
            .screenPadding()
            .transition(.opacity)
        }
    }

    private func answerICloudAsk(enable: Bool) {
        withAnimation(AppAnimation.smooth) { iCloudAskAnswered = true }
        Task { await coordinator.cloudSyncViewModel.answerICloudAsk(enable: enable) }
    }

    private var categoriesSection: some View {
        TransactionCategoryPickerView(
            transactionsViewModel: viewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            transactionStore: coordinator.transactionStore,
            timeFilterManager: timeFilterManager,
            externalSelection: $quickAddCategory
        )
        .screenPadding()
        // The first launch: the grid lit, the rest of Home dimmed, once (`categoryHint`).
        .spotlightAnchor(FeatureTourState.Hint.homeCategories)
        .task(id: coordinator.isFullyInitialized) { await showCategoryHintIfNeeded() }
    }

    /// Once, for a person without transactions yet (a new install after onboarding): a tooltip
    /// over the categories saying a tap adds an expense, for a few seconds. Someone with a
    /// history found that long ago: the hint is only marked as seen.
    private func showCategoryHintIfNeeded() async {
        guard coordinator.isFullyInitialized else { return }
        // Here, with the records counted: how this person's add form saves, once and for good.
        EntrySaveStyle.decide(recordCount: transactionStore.transactionsCount)
        guard !FeatureTourState.hasSeen(.homeCategories) else { return }
        guard transactionStore.transactionsCount == 0 else {
            FeatureTourState.markSeen(.homeCategories)
            return
        }
        // Ten's first-entry card already says where to start; the hint waits until it is hidden,
        // for the next time Home shows.
        guard firstEntryChoices.isEmpty, !categoriesViewModel.customCategories.isEmpty else { return }
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled else { return }
        FeatureTourState.markSeen(.homeCategories)
        // A tap anywhere lifts it (DesignKit's spotlight); leaving Home lifts it too.
        categoryHint = .homeCategories
    }

    @ViewBuilder
    private var errorSection: some View {
        if let error = viewModel.errorMessage {
            InlineStatusText(message: error, type: .error)
                .screenPadding()
        }
    }

    // MARK: - Destinations

    private var settingsDestination: some View {
        SettingsView(
            settingsViewModel: coordinator.settingsViewModel,
            transactionsViewModel: viewModel,
            accountsViewModel: accountsViewModel,
            categoriesViewModel: categoriesViewModel,
            transactionStore: transactionStore,
            depositsViewModel: coordinator.depositsViewModel,
            loansViewModel: coordinator.loansViewModel,
            cloudSyncViewModel: coordinator.cloudSyncViewModel
        )
    }

    private var historyDestination: some View {
        HistoryView(
            transactionsViewModel: viewModel,
            accountsViewModel: accountsViewModel,
            categoriesViewModel: categoriesViewModel,
            paginationController: coordinator.transactionPaginationController,
            initialCategory: nil
        )
        .environment(timeFilterManager)
    }

    // MARK: - Overlays & Backgrounds

    /// Renders the correct full-screen background based on the user's chosen mode.
    @ViewBuilder
    private var homeBackground: some View {
        switch viewModel.appSettings.homeBackgroundMode {
        case .none:
            // No background — system default
            EmptyView()

        case .gradient:
            // Pools of category colour fill the full screen behind all Liquid Glass cards
            // (DesignKit's still AuroraBackground, so the glass never redraws for it).
            // Opacity is user-configurable in Settings (default 0.35) so that the
            // glass layer remains legible at conservative values but can be dialed up.
            //
            // NOTE: previously had `.animation(gentleSpring, value: cachedCategoryWeights)`.
            // Removed — the empty→first-result transition fired in parallel with the
            // home reveal animation while MainActor was still wrapping up initialize().
            // The orbs are mostly hidden behind blur + glass; the spring was barely
            // perceptible yet contributed to the visible jank between fastPath and
            // isFullyInitialized. Subsequent weight changes (filter switch) update
            // instantly, which feels more responsive than a slow spring.
            CategoryGradientBackground(
                weights: homeState.cachedCategoryWeights,
                customCategories: coordinator.categoriesViewModel.customCategories
            )
            .opacity(viewModel.appSettings.homeBackgroundOpacity)
            .ignoresSafeArea(.all, edges: .all)

        case .wallpaper:
            if let wallpaperImage = homeState.wallpaperImage {
                Image(uiImage: wallpaperImage)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: viewModel.appSettings.blurWallpaper ? 20 : 0, opaque: true)
                    .ignoresSafeArea(.all, edges: .all)
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            timeFilterButton
        }
        ToolbarItem(placement: .topBarTrailing) {
            amountsVisibilityButton
        }
        ToolbarItem(placement: .topBarTrailing) {
            settingsButton
        }
    }

    /// Hides every amount in the app ("•••• ₸") or shows them again; the choice is kept in
    /// the settings. Applied at the root (`MainTabView`).
    private var amountsVisibilityButton: some View {
        let hidden = viewModel.appSettings.hidesAmounts
        return Button {
            HapticManager.selection()
            withAnimation(AppAnimation.contentSpring) {
                viewModel.appSettings.hidesAmounts.toggle()
            }
            let newValue = viewModel.appSettings.hidesAmounts
            Task { await coordinator.settingsViewModel.updateHidesAmounts(newValue) }
        } label: {
            Image(symbol: hidden ? "eye.slash" : "eye")
                .foregroundStyle(.primary)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel(hidden
            ? String(localized: "amount.show")
            : String(localized: "amount.hide"))
    }

    private var settingsButton: some View {
        Button {
            HapticManager.light()
            navigationPath.append(HomeDestination.settings)
        } label: {
            Image(symbol: "gearshape")
                .foregroundStyle(.primary)
        }
        .accessibilityLabel(String(localized: "settings.title"))
        .accessibilityIdentifier("home.settingsButton")
    }

    private var timeFilterButton: some View {
        Button(action: {
            HapticManager.light()
            showingTimeFilter = true
        }) {
            HStack(spacing: AppSpacing.xs) {
                Image(symbol: "calendar")
                Text(timeFilterManager.currentFilter.displayName)
                    .font(AppTypography.bodySmall)
                    .fontWeight(.medium)
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel(String(localized: "accessibility.calendar"))
        .accessibilityHint(String(localized: "accessibility.calendarHint"))
    }

    // MARK: - Sheets

    private var timeFilterSheet: some View {
        TimeFilterView(filterManager: timeFilterManager)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
    }

    private var addAccountSheet: some View {
        AccountEditView(
            accountsViewModel: accountsViewModel,
            transactionsViewModel: viewModel,
            account: nil,
            onSave: handleAccountSave,
            onCancel: {
                showingAddAccount = false
            }
        )
    }


    /// Decodes `fileURL` into a UIImage downsampled to `screenSize × scale` pixels.
    /// Returns nil if the file cannot be read or decoded.
    private nonisolated static func downsampleWallpaper(
        at fileURL: URL,
        screenSize: CGSize,
        scale: CGFloat
    ) -> UIImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }

        let maxPixelDimension = max(screenSize.width, screenSize.height) * scale
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: maxPixelDimension,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    // MARK: - Event Handlers

    private func handleAccountSave(_ account: Account) {
        HapticManager.success()
        Task {
            await accountsViewModel.addAccount(
                name: account.name,
                initialBalance: account.initialBalance ?? 0,
                currency: account.currency,
                iconSource: account.iconSource
            )
            showingAddAccount = false
        }
    }

    // MARK: - Reactive Updates
    // Summary and wallpaper update via .task(id:) — SwiftUI manages cancellation
    // and restart automatically. No manual task tracking or onChange chains needed.
}

// MARK: - Skeleton Components

/// Accounts carousel skeleton: 3 cards (200×120) in horizontal scroll.
// MARK: - Preview

#Preview {
    let coordinator = AppCoordinator()
    ContentView()
        .environment(TimeFilterManager())
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        .environment(HomePersistentState())
}
