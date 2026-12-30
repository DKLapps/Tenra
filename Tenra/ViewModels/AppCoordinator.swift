//
//  AppCoordinator.swift
//  Tenra
//
//  Created on 2026
//
//  Coordinator for managing ViewModel dependencies and initialization

import Foundation
import SwiftUI
import CoreData
import Observation
import os

/// Coordinator that manages all ViewModels and their dependencies
/// Provides a single point of initialization and dependency injection
@Observable
@MainActor
class AppCoordinator {
    // MARK: - Repository

    @ObservationIgnored let repository: DataRepositoryProtocol

    // MARK: - ViewModels

    @ObservationIgnored let accountsViewModel: AccountsViewModel
    @ObservationIgnored let categoriesViewModel: CategoriesViewModel
    @ObservationIgnored let depositsViewModel: DepositsViewModel
    @ObservationIgnored let loansViewModel: LoansViewModel
    /// Savings goals (free) and personal debts (Pro): their own CoreData rows (v15).
    @ObservationIgnored let goalStore: GoalStore
    @ObservationIgnored let debtStore: DebtStore
    @ObservationIgnored let assetStore: AssetStore
    /// Ten's wardrobe: what it wears, what is open, the record streak (Services/Agent).
    @ObservationIgnored let tenWardrobe: TenWardrobeStore
    @ObservationIgnored let transactionsViewModel: TransactionsViewModel
    @ObservationIgnored let settingsViewModel: SettingsViewModel
    @ObservationIgnored let insightsViewModel: InsightsViewModel
    @ObservationIgnored let cloudSyncViewModel: CloudSyncViewModel

    /// How dates and amounts are written (Settings › Dates and amounts), on the App Group's defaults:
    /// the same choices `FormatSettings.snapshot` reads before this exists, and the widget.
    /// A change goes through `formatsDidChange`; the tab roots rebuild on its `version`.
    @ObservationIgnored let formatSettings: FormatSettings

    // MARK: - Store

    /// Single Source of Truth for all transaction and recurring operations.
    @ObservationIgnored let transactionStore: TransactionStore

    // MARK: - Coordinators

    /// Single entry point for balance operations.
    @ObservationIgnored let balanceCoordinator: BalanceCoordinator

    // MARK: - Pagination (Task 9)

    /// Read-optimised paginated view over TransactionEntity via NSFetchedResultsController.
    /// TransactionStore remains SSOT for mutations; this controller is presentation-only.
    @ObservationIgnored private(set) var transactionPaginationController: TransactionPaginationController

    // MARK: - Private Properties

    private var isInitialized = false
    private var isFastPathStarted = false

    @ObservationIgnored private let logger = Logger(subsystem: "Tenra", category: "AppCoordinator")

    // Observable loading stage outputs — views bind to these for per-element skeletons
    private(set) var isFastPathDone = false       // accounts + categories ready (~50ms)
    private(set) var isFullyInitialized = false   // transactions + all data ready (~1-3s)

    /// Set when the full load failed. TenraApp then shows the blocking error screen instead of
    /// the app, so no screen can save over data that was never loaded, and `initialize()`
    /// stops before anything that writes (maturation, migrations, the automatic backup).
    /// Cleared by `retryAfterStartupFailure()`.
    private(set) var startupFailure: StoreLoadFailure?

    /// Deep-link target set when the user taps a subscription push notification.
    /// FinancesView observes this and pushes the corresponding subscription detail
    /// once `transactionStore.subscriptions` contains a matching series. Cleared
    /// after navigation via `consumePendingSubscription()`.
    private(set) var pendingSubscriptionSeriesId: String?

    /// A PDF or CSV opened in Tenra from another app ("Open in Tenra"): the assistant opens
    /// and attaches it (AssistantAttachmentSources). Cleared once taken.
    private(set) var pendingAttachment: URL?

    /// What a screen asked Ten about ("Ask Ten" on an account, a category, an insight, the
    /// history, …): the assistant opens a new chat with questions about it. Cleared once taken.
    private(set) var assistantTopic: AssistantTopic?

    /// A message Ten wrote that the person chose to go through on Home: the assistant opens and
    /// asks its question. Cleared once taken.
    private(set) var pendingNotice: AssistantNotice?

    /// A message Ten wrote whose one-tap action the person chose (AssistantNoticeAction): the
    /// assistant opens with the draft the phone made for it. Cleared once taken.
    private(set) var pendingNoticeAction: AssistantNotice?

    /// What a widget or the Control Center button asked for (`tenra://add`): Home opens the
    /// add-transaction form for the category, or with none the assistant (Home where it does
    /// not run). Cleared once taken.
    private(set) var pendingQuickAdd: QuickAdd?

    /// Onboarding's "Read a bank statement" (OnboardingViewModel.FollowUp.statement): the
    /// assistant opens its file picker, or without the assistant the import tab opens. Cleared
    /// once taken.
    private(set) var pendingStatementPick = false

    /// The year whose review a link asked for (`tenra://year-review`, the App Store's in-app
    /// event): MainTabView opens it over the whole app. Cleared once taken.
    private(set) var pendingYearReview: Int?

    nonisolated struct QuickAdd: Equatable, Sendable {
        /// An expense category's name; nil opens the assistant.
        let category: String?
    }

    /// Cold-launch stash: when iOS launches the app from a notification tap, the
    /// `userNotificationCenter(_:didReceive:)` handler runs BEFORE `AppCoordinator`
    /// is constructed (the coordinator waits for CoreData prewarm). AppDelegate
    /// writes here so `init()` can consume the deep-link as soon as the
    /// coordinator exists. MainActor-isolated via the enclosing class isolation.
    static var pendingDeepLinkSeriesIdOnLaunch: String?

    /// Cold-launch stash for a tapped spending reminder (SpendingReminder): AppDelegate writes
    /// the add request before the coordinator exists; `init()` makes it `pendingQuickAdd`.
    static var pendingQuickAddOnLaunch: QuickAdd?

    /// Takes the stash once: `init()` when the tap launched Tenra, else MainTabView (the
    /// warm notification, or the first activation when a background intent had already built
    /// the coordinator).
    static func takeLaunchQuickAdd() -> QuickAdd? {
        defer { pendingQuickAddOnLaunch = nil }
        return pendingQuickAddOnLaunch
    }

    // MARK: - Assistant

    @ObservationIgnored private var assistantModel: AssistantViewModel?
    /// The assistant's kept threads, one store for the chat and the sealing of forgotten facts,
    /// so their writes keep their order (OrderedWork). In the CoreData store; previews on
    /// UserDefaults keep threads in memory.
    @ObservationIgnored private lazy var threadStore: AgentThreadStore? = repository is CoreDataRepository ? AgentThreadStore() : nil
    @ObservationIgnored private var assistantStoreResetObserver: NSObjectProtocol?

    /// "Delete all data" and a restored backup replace the store (storeDidResetNotification):
    /// Ten's open thread and its messages on Home belong to the old data. The thread must not
    /// be written into the new store, and the messages name the old goals, debts and
    /// subscriptions.
    private func observeStoreResetForAssistant() {
        guard assistantStoreResetObserver == nil, repository is CoreDataRepository else { return }
        assistantStoreResetObserver = NotificationCenter.default.addObserver(
            forName: CoreDataStack.storeDidResetNotification,
            object: CoreDataStack.shared,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                AssistantInbox.shared.clear()
                AttentionDismissals.shared.clear()
                WeekReviewAnswers.shared.clear()
                self?.assistantModel?.storeDidReset()
            }
        }
    }

    /// Ten's server (Info.plist `TenraAssistantURL`): one client, so the chat and the asset
    /// screen's estimate share its App Attest key; nil while it is not configured.
    @ObservationIgnored private var agentServerClient: AgentServerClient?

    private func agentServer() -> AgentServerClient? {
        if let agentServerClient { return agentServerClient }
        guard let url = AgentConfig.serverURL else { return nil }
        let attestation = AgentAttestation.isSupported ? AgentAttestation(baseURL: url) : nil
        let server = AgentServerClient(baseURL: url, attestation: attestation) {
            await MainActor.run { PremiumManager.shared.appUserID }
        }
        agentServerClient = server
        return server
    }

    /// The asset screen's "Estimate from listings" (docs/domains/assets.md): shown once the
    /// server says it values assets (`checkAssetEstimates`, once a launch).
    private(set) var assetEstimatesAvailable = false
    @ObservationIgnored private var assetEstimatesChecked = false

    /// The estimate's transport; nil without a server and in the screenshot demo.
    var assetEstimateTransport: AgentValuationTransport? {
        #if DEBUG
        if ScreenshotDemoMode.isActive { return nil }
        #endif
        return agentServer()
    }

    /// Asks the server's health whether estimates are on, once a launch.
    func checkAssetEstimates() async {
        guard !assetEstimatesChecked else { return }
        assetEstimatesChecked = true
        guard assetEstimateTransport != nil, let server = agentServer() else { return }
        assetEstimatesAvailable = await server.valuationAvailable()
    }

    /// The AI assistant's thread, made on first use; nil while its server is not configured
    /// (Info.plist `TenraAssistantURL`, docs/domains/assistant.md §12). Without Pro it spends
    /// the free allowance, and the server needs App Attest (§8).
    func assistant() -> AssistantViewModel? {
        if let assistantModel { return assistantModel }
        guard let server = agentServer() else { return nil }
        observeStoreResetForAssistant()
        var client: AgentTransport = server
        // estimate_asset_value asks the same server (POST /v1/valuation).
        var valuation: AgentValuationTransport? = server
        #if DEBUG
        // Screenshot capture: no App Attest and no network in the Simulator.
        if ScreenshotDemoMode.isActive {
            client = ScreenshotDemoTransport(reply: .current())
            valuation = nil
        }
        #endif
        let store = transactionStore
        let accounts = accountsViewModel
        let memory = AgentMemory.shared
        let goals = goalStore
        let debts = debtStore
        let assets = assetStore
        let backups = cloudSyncViewModel
        let drafts = AgentDraftBook(writer: .app(
            store: store,
            categoriesViewModel: categoriesViewModel,
            memory: memory,
            goals: goals,
            debts: debts,
            assets: assets,
            accountsViewModel: accountsViewModel,
            feedback: feedbackTransport,
            isPro: { PremiumManager.shared.isPro }
        ))
        let toolkit = FinanceToolkit(
            store: store,
            insights: insightsViewModel,
            drafts: drafts,
            memory: memory,
            goals: goals,
            debts: debts,
            assets: assets,
            valuation: valuation,
            isPro: { PremiumManager.shared.isPro },
            suggestAccount: { category in accounts.suggestedAccount(forCategory: category, transactions: store.transactions)?.id }
        )
        // FastPath: the voice parser reads a plain record, the toolkit drafts it.
        let parser = VoiceInputParser(
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            transactionsViewModel: transactionsViewModel
        )
        let fastPath = AssistantViewModel.FastPath { text in
            let operations = parser.parseMulti(text)
            guard AgentFastPath.isRecord(text, operations: operations, clauses: VoiceInputSegmenter.segment(text).count),
                  let drafted = await toolkit.fastPathOperations(for: operations, message: text) else { return nil }
            return AssistantViewModel.FastPath.Draft(
                operations: drafted,
                guessesCategory: AgentFastPath.guessesCategory(operations)
            )
        }
        let usage = AssistantUsageStore()
        let threads = threadStore
        let model = AssistantViewModel(
            conversation: AgentConversation(transport: client, toolkit: toolkit),
            context: {
                await memory.load()
                await goals.load()
                await debts.load()
                await assets.load()
                let state = AgentContextSnapshot.AppState(
                    isPro: PremiumManager.shared.isPro,
                    freeAccountLimit: PremiumConfig.freeAccountLimit,
                    freePlaces: Self.freePlaces(Self.kept(accounts: store.accounts, debts: debts, assets: assets)),
                    capturing: WalletCaptureStore.shared.hasEverCaptured,
                    onReview: WalletCaptureStore.shared.toReview.count,
                    automaticBackups: backups.automaticBackupsEnabled,
                    iCloudBackups: backups.iCloudEnabled,
                    lastBackup: backups.backups.map(\.date).max(),
                    spendingReminder: UserDefaults.standard.bool(forKey: SpendingReminder.enabledKey),
                    budgets: store.categories.filter { ($0.budgetAmount ?? 0) > 0 }.count
                )
                return AgentContextBuilder.text(for: AgentContextSnapshot(
                    store: store, facts: memory.facts, goals: goals.goals, debts: debts.debts, assets: assets.held,
                    state: state
                ))
            },
            access: AssistantViewModel.Access(
                isPro: { PremiumManager.shared.isPro },
                loadUsage: { usage.load() },
                saveUsage: { usage.save($0) },
                freeVoiceLeft: { FreeUsageStore.shared.voiceLeft() },
                spendFreeVoice: { FreeUsageStore.shared.spendVoice() }
            ),
            drafts: drafts,
            describeDraft: { toolkit.describe($0) },
            fastPath: fastPath,
            persistence: threads.map { threads in
                AssistantViewModel.Persistence(
                    load: { await threads.latest() },
                    save: { await threads.save($0) },
                    recent: { await threads.recent(limit: $0) },
                    thread: { await threads.thread(id: $0) },
                    delete: { await threads.delete(id: $0) }
                )
            }
        )
        // A question to Ten counts towards the scholar's cap once it has its answer.
        model.onAsked = { [weak wardrobe = tenWardrobe] in wardrobe?.noteQuestion() }
        assistantModel = model
        return model
    }

    func setPendingSubscription(seriesId: String) {
        pendingSubscriptionSeriesId = seriesId
    }

    func consumePendingSubscription() {
        pendingSubscriptionSeriesId = nil
    }

    /// How many of each section the free plan counts are kept now (`FreeLimit`). What is not
    /// loaded yet is left out: its zero would read as "none".
    static func kept(accounts: [Account], debts: DebtStore?, assets: AssetStore?) -> [FreeLimit: Int] {
        var kept: [FreeLimit: Int] = [:]
        if !accounts.isEmpty {
            kept[.accounts] = accounts.count { !$0.isDeposit && !$0.isLoan }
            kept[.deposits] = accounts.count { $0.isDeposit }
            kept[.loans] = accounts.count { $0.isLoan && !$0.isPaidOffLoan }
        }
        if let debts, debts.isLoaded { kept[.debts] = debts.openCount }
        if let assets, assets.isLoaded { kept[.assets] = assets.held.count }
        return kept
    }

    /// The free plan's places for Ten's context: "deposits 0 of 1 free, loans 1 of 1 free". The
    /// regular accounts have their own words in the line.
    static func freePlaces(_ kept: [FreeLimit: Int]) -> String? {
        let places = FreeLimit.allCases.compactMap { limit -> String? in
            guard limit != .accounts, let count = kept[limit] else { return nil }
            return "\(limit.rawValue) \(count) of \(limit.count) free"
        }
        return places.isEmpty ? nil : places.joined(separator: ", ")
    }

    /// A URL the app was opened with: Tenra's own (`tenra://`, from a widget or Control Center)
    /// or a file another app handed over.
    func open(_ url: URL) {
        if url.scheme == Self.urlScheme {
            handleDeepLink(url)
        } else {
            openAttachment(url)
        }
    }

    /// The app's URL scheme (Info.plist CFBundleURLTypes).
    nonisolated static let urlScheme = "tenra"

    /// `tenra://add`, `tenra://add?category=<name>` and `tenra://year-review`; anything else
    /// is ignored.
    func handleDeepLink(_ url: URL) {
        if let request = Self.quickAdd(from: url) {
            pendingQuickAdd = request
        } else if let year = Self.yearReview(from: url, now: Date()) {
            pendingYearReview = year
        }
    }

    /// `tenra://year-review`: the year whose review shows today (YearReviewWindow, 15 December
    /// to 31 January), nil outside that window, where the link only opens the app.
    nonisolated static func yearReview(from url: URL, now: Date, calendar: Calendar = .current) -> Int? {
        guard url.scheme == urlScheme, url.host() == "year-review" else { return nil }
        return YearReviewWindow.year(on: now, calendar: calendar)
    }

    func consumePendingYearReview() -> Int? {
        defer { pendingYearReview = nil }
        return pendingYearReview
    }

    nonisolated static func quickAdd(from url: URL) -> QuickAdd? {
        guard url.scheme == urlScheme, url.host() == "add" else { return nil }
        let category = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "category" }?.value
        return QuickAdd(category: category?.isEmpty == false ? category : nil)
    }

    func consumePendingQuickAdd() -> QuickAdd? {
        defer { pendingQuickAdd = nil }
        return pendingQuickAdd
    }

    /// A file handed over by another app; anything but a PDF or a CSV is ignored.
    func openAttachment(_ url: URL) {
        guard url.isFileURL, ["pdf", "csv"].contains(url.pathExtension.lowercased()) else { return }
        pendingAttachment = url
    }

    func consumePendingAttachment() -> URL? {
        defer { pendingAttachment = nil }
        return pendingAttachment
    }

    func pickStatement() {
        pendingStatementPick = true
    }

    func consumePendingStatementPick() -> Bool {
        defer { pendingStatementPick = false }
        return pendingStatementPick
    }

    /// Opens what Ten's wardrobe has earned now: the record streak, the records, the goals, the
    /// budgets, the season, a holiday (plan-ten-gamification.md §7.3). Runs once the app has loaded,
    /// on every return to it, after a first goal or a goal reached, and when the wardrobe opens, so the taqiya opens on Nauryz without a visit
    /// to the wardrobe that day.
    func refreshTenWardrobe() async {
        // Not before the records are read: a count of nothing would stay, and what opens would not
        // be told to someone who has records.
        guard isFullyInitialized else { return }
        await goalStore.load()
        // Imported ones among them: nothing tells them apart any more.
        tenWardrobe.seedRecords {
            transactionStore.transactions.count { $0.recurringSeriesId == nil && $0.type != .depositInterestAccrual }
        }
        // Counted only while it can still open something.
        let recordDays = tenWardrobe.isOpen(.aquarium) ? 0 : AssistantWardrobe.recordDays(transactionStore.transactions)
        tenWardrobe.refreshUnlocks(AssistantWardrobe.Earned(
            recordDays: recordDays,
            hasGoal: !goalStore.goals.isEmpty,
            hasReachedGoal: goalStore.goals.contains { $0.reachedAt != nil },
            hasBudget: transactionStore.categories.contains { ($0.budgetAmount ?? 0) > 0 },
            hasBudgetMonth: TenMoments.shared.hasCelebratedBudgetMonth
        ))
    }

    /// Ten writes first about the subscriptions charged tomorrow, the debts due tomorrow, the
    /// goals behind their schedule, the assets whose valuation is out of date, the long loans
    /// without an asset and auto-capture
    /// not set up (AssistantInbox); insights and the weekly summary post from the insights
    /// recompute.
    func refreshAssistantInbox(now: Date = Date()) {
        guard AssistantAvailability.isAvailable else { return }
        observeStoreResetForAssistant()
        if let subjects = assistantNoticeSubjects {
            AssistantInbox.shared.drop(outside: subjects)
        }
        AssistantInbox.shared.post(assistantNoticeCandidates(now: now), now: now)
    }

    /// The messages `refreshAssistantInbox` posts, as they read now (a format change writes the
    /// kept ones again with them).
    private func assistantNoticeCandidates(now: Date) -> [AssistantNotice] {
        let scheduler = SubscriptionNotificationScheduler.shared
        var candidates = AssistantNotices.charges(
            subscriptions: transactionStore.activeSubscriptions,
            nextCharge: { scheduler.calculateNextChargeDate(for: $0, today: now) },
            now: now
        )
        candidates += AssistantNotices.debtsDue(debtStore.debts, now: now)
        candidates += AssistantNotices.goalsBehind(goalStore.goals, saved: { [goalStore] in goalStore.saved(for: $0) }, now: now)
        candidates += AssistantNotices.staleAssets(assetStore.held, summary: { [assetStore] in assetStore.summary(for: $0, today: now) }, now: now)
        candidates += AssistantNotices.loansWithoutAsset(transactionStore.accounts, assets: assetStore.assets, now: now)
        if let nudge = AssistantNotices.setupNudge(
            entries: transactionStore.transactionsCount,
            capturing: WalletCaptureStore.shared.hasEverCaptured,
            cardHidden: UserDefaults.standard.bool(forKey: AutoCaptureSetupCard.hiddenKey),
            now: now
        ) {
            candidates.append(nudge)
        }
        if let tidy = AssistantNotices.tidy(entries: transactionStore.transactionsCount, now: now) {
            candidates.append(tidy)
        }
        if let ask = AssistantNotices.feedbackAsk(round: feedbackRound(now: now), now: now) {
            candidates.append(ask)
        }
        if feedbackTransport != nil,
           let ask = AssistantNotices.trialRenewalOff(PremiumManager.shared.proStatus, now: now) {
            candidates.append(ask)
        }
        if let review = yearReviewNotice(now: now) {
            candidates.append(review)
        }
        if let plan = januaryPlanNotice(now: now) {
            candidates.append(plan)
        }
        return candidates
    }

    /// The transactions behind the totals: without the accounts outside the total balance.
    private var countedTransactions: [Transaction] {
        CountedMoney(accounts: transactionStore.accounts).transactions(transactionStore.transactions)
    }

    /// "The plan for January", once a year in its first days (JanuaryPlan) for someone with
    /// enough expenses to plan from. Skipped once its key is posted (by the message itself or by
    /// the year review's button).
    private func januaryPlanNotice(now: Date) -> AssistantNotice? {
        guard isFullyInitialized, let year = JanuaryPlan.postingYear(on: now) else { return nil }
        let notice = AssistantNotices.januaryPlan(year: year, now: now)
        guard !AssistantInbox.shared.hasPosted(notice.id),
              JanuaryPlan.isEligible(year: year, transactions: countedTransactions)
        else { return nil }
        return notice
    }

    /// The year review's "Plan for January": Ten's chat with the plan's question, as the message
    /// on Home would open it. Its key counts as posted, so January's message does not offer the
    /// plan again.
    func startJanuaryPlan(now: Date = Date()) {
        let notice = AssistantNotices.januaryPlan(year: JanuaryPlan.year(on: now), now: now)
        AssistantInbox.shared.markPosted(notice.id, now: now)
        goThrough(notice)
    }

    /// "Your year in review is ready", once a year in its window (YearReviewWindow) for someone
    /// it has enough to review. The light check skips a year whose message already posted.
    private func yearReviewNotice(now: Date) -> AssistantNotice? {
        guard isFullyInitialized, let year = YearReviewWindow.year(on: now) else { return nil }
        let notice = AssistantNotices.yearReview(year: year, now: now)
        guard !AssistantInbox.shared.hasPosted(notice.id),
              YearReviewBuilder.isEligible(year: year, transactions: countedTransactions, now: now)
        else { return nil }
        return notice
    }

    /// The round of "what do you think of Tenra?" open now (FeedbackAsk); nil where the message
    /// could not be sent (no server, no App Attest) and in the screenshot demo.
    private func feedbackRound(now: Date) -> Int? {
        guard feedbackTransport != nil else { return nil }
        return FeedbackAsk.round(
            installed: RatingPromptService.installDate(),
            entries: transactionStore.transactionsCount,
            lastRecorded: SpendingReminder.lastRecorded(),
            now: now
        )
    }

    /// Where the feedback talk sends what the person wrote (`POST /v1/feedback`); nil without a
    /// server, on a device without App Attest and in the screenshot demo.
    var feedbackTransport: AgentFeedbackTransport? {
        #if DEBUG
        if ScreenshotDemoMode.isActive { return nil }
        #endif
        guard AgentAttestation.isSupported else { return nil }
        return agentServer()
    }

    /// What Ten's messages may still talk about (AssistantNotices.Subjects); nil until every
    /// store has read its data, when an empty list would mean "not read yet".
    var assistantNoticeSubjects: AssistantNotices.Subjects? {
        guard isFullyInitialized, goalStore.isLoaded, debtStore.isLoaded, assetStore.isLoaded else { return nil }
        return AssistantNotices.Subjects(
            subscriptions: Set(transactionStore.activeSubscriptions.map(\.id)),
            debts: Set(debtStore.debts.filter { !$0.isSettled }.map(\.id)),
            goals: Set(goalStore.goals.map(\.id)),
            capturing: WalletCaptureStore.shared.hasEverCaptured,
            staleAssets: Set(assetStore.staleAssets().map(\.id)),
            loansWithoutAsset: Set(AssistantNotices.loansWithoutAsset(transactionStore.accounts, assets: assetStore.assets, now: Date()).compactMap(\.subjectId)),
            feedbackRound: feedbackRound(now: Date()),
            billingIssue: PremiumManager.shared.proStatus?.billingIssue == true,
            reviewYear: YearReviewWindow.year(on: Date()),
            planYear: JanuaryPlan.shownYear(on: Date())
        )
    }

    func ask(about topic: AssistantTopic) {
        assistantTopic = topic
    }

    func consumeAssistantTopic() -> AssistantTopic? {
        defer { assistantTopic = nil }
        return assistantTopic
    }

    func goThrough(_ notice: AssistantNotice) {
        pendingNotice = notice
    }

    func act(on notice: AssistantNotice) {
        pendingNoticeAction = notice
    }

    func consumePendingNoticeAction() -> AssistantNotice? {
        defer { pendingNoticeAction = nil }
        return pendingNoticeAction
    }

    func consumePendingNotice() -> AssistantNotice? {
        defer { pendingNotice = nil }
        return pendingNotice
    }

    // MARK: - Onboarding gate

    /// True on first launch (until the user completes onboarding). Mutated by
    /// `completeOnboarding()` and `resetOnboarding()`. Read by `TenraApp.swift`
    /// to decide whether to show `OnboardingFlowView` or `MainTabView`.
    private(set) var needsOnboarding: Bool = !OnboardingState.isCompleted

    func completeOnboarding(_ outcome: ActivationAttributes.OnboardingOutcome = .finished) {
        OnboardingState.markCompleted()
        needsOnboarding = false
        ActivationAttributes.noteOnboarding(outcome)
        logger.info("onboarding_finished outcome=\(outcome.rawValue, privacy: .public)")
    }

    func resetOnboarding() {
        OnboardingState.reset()
        needsOnboarding = true
        logger.info("onboarding_reset")
    }

    /// iCloud-restore mitigation: if accounts already exist after the fast path
    /// finishes (e.g. user restored from an iCloud backup on a new device),
    /// auto-mark onboarding as completed and skip the flow.
    func reconcileOnboardingAfterFastPath() {
        guard !OnboardingState.isCompleted else { return }
        guard !accountsViewModel.accounts.isEmpty else { return }
        OnboardingState.markCompleted()
        needsOnboarding = false
        logger.info("onboarding_skipped_due_to_existing_data accountsCount=\(self.accountsViewModel.accounts.count, privacy: .public)")
    }

    // MARK: - Initialization

    /// - Parameter formatDefaults: Where the format choices live; nil = the App Group (tests
    ///   pass a suite of their own).
    init(repository: DataRepositoryProtocol? = nil, formatDefaults: UserDefaults? = nil) {
        self.repository = repository ?? CoreDataRepository()
        self.formatSettings = FormatSettings(
            defaults: formatDefaults ?? UserDefaults(suiteName: WidgetSnapshotStore.appGroup) ?? .standard
        )

        // Task 9: Pagination controller — uses CoreDataStack.shared viewContext for FRC.
        self.transactionPaginationController = TransactionPaginationController(stack: CoreDataStack.shared)

        // Initialize ViewModels in dependency order
        // 1. Accounts (no dependencies)
        self.accountsViewModel = AccountsViewModel(repository: self.repository)

        // 2. Initialize BalanceCoordinator FIRST (before TransactionsViewModel to avoid circular dependencies)
        self.balanceCoordinator = BalanceCoordinator(
            repository: self.repository,
            cacheManager: nil  // Will be set later after TransactionsViewModel is created
        )

        // 3. Transactions — create first to access currencyService and appSettings
        self.transactionsViewModel = TransactionsViewModel(repository: self.repository)

        // 3.1 Initialize TransactionStore (single source of truth for transactions + recurring)
        // RecurringStore created first; TransactionStore owns it.
        let recurringStore = RecurringStore(repository: self.repository)
        self.transactionStore = TransactionStore(
            repository: self.repository,
            balanceCoordinator: self.balanceCoordinator,
            recurringStore: recurringStore,
            cacheCapacity: 1000
        )

        // 3. Categories (depends on TransactionsViewModel for currency conversion)
        self.categoriesViewModel = CategoriesViewModel(
            repository: self.repository,
            currencyService: transactionsViewModel.currencyService,
            appSettings: transactionsViewModel.appSettings
        )

        // 5. Deposits (depends on Accounts)
        self.depositsViewModel = DepositsViewModel(repository: self.repository, accountsViewModel: accountsViewModel)

        // 6. Loans (depends on Accounts) — mirrors DepositsViewModel pattern
        self.loansViewModel = LoansViewModel(repository: self.repository, accountsViewModel: accountsViewModel)

        // 6.1 Goals and debts, outside the repository facade; previews on UserDefaults keep
        // them in memory.
        let keepsInStore = self.repository is CoreDataRepository
        self.goalStore = GoalStore(repository: keepsInStore ? GoalRepository() : nil)
        self.debtStore = DebtStore(repository: keepsInStore ? DebtRepository() : nil)
        self.assetStore = AssetStore(repository: keepsInStore ? AssetRepository() : nil)
        let wardrobe = TenWardrobeStore()
        self.tenWardrobe = wardrobe
        // Ten wears in a moment what he wears everywhere (TenMoments).
        TenMoments.shared.outfit = { wardrobe.outfit() }
        TenMoments.shared.wear = { wardrobe.wear($0) }
        TenMoments.shared.chooseLook = { wardrobe.choose($0) }
        // Ten's look reaches the views through the environment (MainTabView); the moments' own
        // window and the pictures on notifications read the app's.
        wardrobe.onLook = { DesignKitTheme.creature = $0 }
        // Where the person is, on every usage event (UsageEvents, plan-sales §4): no
        // identifier, only these labels.
        let usageStore = transactionStore
        let usageDebts = debtStore
        let usageAssets = assetStore
        UsageEvents.shared.traits = { [weak usageStore, weak usageDebts, weak usageAssets] in
            let premium = PremiumManager.shared
            let plan = premium.isFounder ? "founder" : premium.proStatus?.isTrial == true ? "trial" : premium.isPro ? "pro" : "free"
            return UsageTraits(
                plan: plan,
                entries: usageStore?.transactions.count ?? 0,
                reminder: SpendingReminder.isEnabled(),
                capture: WalletCaptureStore.shared.firstCaptureAt != nil,
                onboarding: UserDefaults.standard.string(forKey: "activation.onboarding") ?? "none",
                kept: Self.kept(accounts: usageStore?.accounts ?? [], debts: usageDebts, assets: usageAssets)
            )
        }

        // 7. Setup SettingsViewModel
        let storageService = SettingsStorageService()
        let wallpaperService = WallpaperManagementService()
        let validationService = SettingsValidationService()

        // Initialize coordinators for dangerous operations
        let dataResetCoordinator = DataResetCoordinator(
            transactionsViewModel: transactionsViewModel,
            accountsViewModel: accountsViewModel,
            categoriesViewModel: categoriesViewModel,
            transactionStore: transactionStore,
            depositsViewModel: depositsViewModel
        )

        let exportCoordinator = ExportCoordinator(
            transactionsViewModel: transactionsViewModel,
            accountsViewModel: accountsViewModel
        )

        // CSVImportCoordinator created lazily in ImportFlowCoordinator (requires csvFile headers)
        let csvImportCoordinator: CSVImportCoordinatorProtocol? = nil

        // Create SettingsViewModel with all dependencies
        self.settingsViewModel = SettingsViewModel(
            storageService: storageService,
            wallpaperService: wallpaperService,
            resetCoordinator: dataResetCoordinator,
            validationService: validationService,
            exportCoordinator: exportCoordinator,
            importCoordinator: csvImportCoordinator,
            transactionsViewModel: transactionsViewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            initialSettings: transactionsViewModel.appSettings
        )
        // Initialize InsightsService and InsightsViewModel
        let insightsFilterService = TransactionFilterService()
        let insightsQueryService = TransactionQueryService()

        // Insights uses CategoryBudgetService only as a namespace for static
        // array-scan helpers (legacy path). It runs nonisolated on background
        // and cannot read the MainActor-isolated aggregate indexes; the store
        // reference is therefore unused here.
        let insightsBudgetService = CategoryBudgetService(store: nil)
        let insightsService = InsightsService(
            filterService: insightsFilterService,
            queryService: insightsQueryService,
            budgetService: insightsBudgetService
        )
        self.insightsViewModel = InsightsViewModel(
            insightsService: insightsService,
            transactionStore: self.transactionStore,
            transactionsViewModel: self.transactionsViewModel
        )

        // Backups VM. CloudKit DB sync removed 2026-04-22; backups live in Documents/Backups
        // or, when the user opts in, the iCloud Drive ubiquity container.
        let cloudBackupService = CloudBackupService()
        self.cloudSyncViewModel = CloudSyncViewModel(backupService: cloudBackupService)
        self.cloudSyncViewModel.appCoordinator = self
        // Prime the iCloud container URL off the main thread (first resolve can block).
        Task.detached(priority: .utility) { cloudBackupService.prepareICloud() }

        // @Observable handles change propagation automatically - no manual observer setup needed

        // TransactionsViewModel subscribes to CategoriesViewModel for category updates
        transactionsViewModel.setCategoriesViewModel(categoriesViewModel)

        // Inject BalanceCoordinator into ViewModels
        accountsViewModel.balanceCoordinator = balanceCoordinator
        transactionsViewModel.balanceCoordinator = balanceCoordinator
        depositsViewModel.balanceCoordinator = balanceCoordinator
        loansViewModel.balanceCoordinator = balanceCoordinator
        // A goal with a linked account follows its live balance.
        goalStore.accountBalance = { [weak self] accountId in
            guard let self, let account = self.transactionStore.accounts.first(where: { $0.id == accountId }) else { return nil }
            return GoalStore.AccountBalance(
                amount: self.balanceCoordinator.balances[accountId] ?? account.balance,
                currency: account.currency
            )
        }

        // An asset with a mortgage or a car loan reads what is left of it from the loan account.
        assetStore.loanBalance = { [weak self] accountId in
            guard let self,
                  let account = self.transactionStore.accounts.first(where: { $0.id == accountId }),
                  let loanInfo = account.loanInfo else { return nil }
            return AssetValuationMath.LoanBalance(
                amount: NSDecimalNumber(decimal: loanInfo.remainingPrincipal).doubleValue,
                currency: account.currency
            )
        }

        // The payments linked to or removed from an asset by hand, by id.
        assetStore.transactionsWithIds = { [weak self] ids in
            guard let self else { return [] }
            return ids.compactMap { self.transactionStore.transactionById[$0] }
        }

        // A sold asset's money: the incomes around the sale day (stored day keys sort as days).
        assetStore.incomesOnDays = { [weak self] days in
            guard let self else { return [] }
            return self.transactionStore.transactions.filter { $0.type == .income && days.contains($0.date) }
        }

        // An asset's rent and upkeep: the transactions of its linked category (and any of its
        // subcategories), from the category index.
        assetStore.transactionsOfLink = { [weak self] link, type in
            guard let self, let category = self.transactionStore.categoryById[link.categoryId] else { return [] }
            let store = self.transactionStore
            return AssetStore.transactions(
                ofLink: link,
                type: type,
                in: store.transactionsByCategoryName[category.name] ?? [],
                subcategories: { store.subcategoryIdsByTransactionId[$0] }
            )
        }
        // Net worth counts the assets and the personal debts: Insights reads them when a pass
        // starts, and recomputes when they change.
        insightsViewModel.netWorthHoldings = { [weak self] in
            guard let self else { return .empty }
            return NetWorthCalculator.Holdings(
                assets: self.assetStore.netWorthHoldings,
                owedToMe: self.debtStore.netWorthHoldings(.owedToMe),
                iOwe: self.debtStore.netWorthHoldings(.iOwe),
                timelines: self.assetStore.netWorthTimelines,
                debts: self.debtStore.debts
            )
        }
        assetStore.didChange = { [weak self] in self?.insightsViewModel.invalidateAndRecompute() }
        debtStore.didChange = { [weak self] in self?.insightsViewModel.invalidateAndRecompute() }
        // The top merchant counts the person's brands and linked operations.
        insightsViewModel.merchantBrands = { MerchantGroupStore.shared.brands }
        MerchantGroupStore.shared.didChange = { [weak self] in self?.insightsViewModel.invalidateAndRecompute() }

        // Inject TransactionStore into ViewModels
        transactionsViewModel.transactionStore = transactionStore

        accountsViewModel.transactionStore = transactionStore
        categoriesViewModel.transactionStore = transactionStore

        // Set coordinator reference in TransactionStore for automatic sync after mutations
        transactionStore.coordinator = self

        // Back-reference so SettingsViewModel can call coordinator.resetOnboarding()
        // after resetAllData() — set after all stored properties are initialized.
        settingsViewModel.coordinator = self

        categoriesViewModel.setupTransactionStoreObserver()

        // Cold-launch deep link: AppDelegate may have stashed a tapped subscription
        // notification's seriesId before this coordinator existed. Pick it up so the
        // first MainTabView render can react to it via .onChange(initial: true).
        if let stashed = Self.pendingDeepLinkSeriesIdOnLaunch {
            self.pendingSubscriptionSeriesId = stashed
            Self.pendingDeepLinkSeriesIdOnLaunch = nil
        }
        // A tapped spending reminder opens the way to record an expense.
        if let stashed = Self.takeLaunchQuickAdd() {
            self.pendingQuickAdd = stashed
        }

        // Every record, in the app or by a background intent, reaches the evening reminder and
        // the activation milestones; a new recurring payment counts as recording today.
        transactionStore.onRecorded = { [weak store = transactionStore] transactions in
            SpendingReminder.noteRecorded(transactions)
            // Something is recorded: the first-entry reminder has nothing to ask.
            if UserDefaults.standard.bool(forKey: FirstEntryNudge.scheduledKey) { FirstEntryNudge.cancel() }
            ActivationAttributes.noteRecorded(transactions, total: store?.transactions.count ?? 0)
        }
        transactionStore.onSeriesCreated = { _ in SpendingReminder.noteSeriesCreated() }
        // The person's own records (no imports) move Ten's record streak.
        transactionStore.onOwnRecords = { [weak wardrobe = tenWardrobe] transactions in
            wardrobe?.noteRecords(transactions)
            // The usage counts' own entries: no statement's rows, no series payments.
            UsageEvents.shared.noteOwnRecords(transactions)
        }
        // Something opened in Ten's wardrobe: he says so in a moment, "Wear it" puts it on. During
        // onboarding, and before the first record (the scarf in winter), it is only the dot on the
        // hanger.
        tenWardrobe.onOpened = { [weak self] things in
            guard let self, !self.needsOnboarding, self.tenWardrobe.records > 0 else { return }
            TenMoments.shared.noteOpened(things)
        }
        tenWardrobe.onLookOpened = { [weak self] look in
            guard let self, !self.needsOnboarding, self.tenWardrobe.records > 0 else { return }
            TenMoments.shared.celebrate(.look(look), key: AssistantWardrobe.storedName(look))
        }
        // A first goal or one reached opens Ten's party hat or crown at once, not on the next
        // visit to the wardrobe.
        goalStore.onMilestone = { [weak self] in
            Task { await self?.refreshTenWardrobe() }
        }

        // A fact Ten forgot (Settings or a saved draft) leaves every kept chat that mentions it:
        // they are sealed, the open one too, and go no further to the model.
        let sealingThreads = threadStore
        AgentMemory.shared.onForget = { [weak self] texts in
            await sealingThreads?.seal(mentioning: texts)
            self?.assistantModel?.forgot(texts)
        }

        // Settings › Dates and amounts, or the phone's region: everything that writes dates and amounts.
        formatSettings.onChange = { [weak self] formats in self?.formatsDidChange(formats) }

        // No initial sync here — TransactionStore is empty at this point. The first
        // useful sync happens in initialize() after loadData() populates the store.
        // Calling sync here just resets InsightsVM's empty caches and dirties Observable
        // dependencies before the first frame is even rendered.
    }

    // MARK: - Public Methods

    /// Fast-path startup: loads accounts + categories + settings (<50ms combined).
    /// Call this first so the UI can appear. Full initialization continues via initialize().
    func initializeFastPath() async {
        guard !isFastPathStarted else { return }
        isFastPathStarted = true

        // Run accounts/categories fetch and settings read in parallel — they share no
        // state and used to be serialized through three sequential awaits.
        async let accountsLoad: Void = {
            do {
                try await self.transactionStore.loadAccountsOnly()
            } catch {
                // Not fatal here: initialize() runs the full load next and stops the app
                // with the error screen if that fails too.
                self.logger.error("Fast-path load failed: \(error.localizedDescription, privacy: .public)")
            }
        }()
        async let settingsLoad: Void = self.settingsViewModel.loadSettingsOnly()
        _ = await (accountsLoad, settingsLoad)

        // Sync the store's base currency from settings. It was previously hardcoded to
        // "KZT" and never updated, so non-KZT users had aggregates/insights computed in
        // the wrong currency. Set before loadData()/maturation so any (re)build uses the
        // correct unit; the day-change repair then rebuilds any stale persisted snapshot.
        transactionStore.baseCurrency = settingsViewModel.settings.baseCurrency

        // Calling without transactions so accounts briefly show their persisted balance.
        // initialize() will register accounts again after full transaction load.
        await balanceCoordinator.registerAccounts(transactionStore.accounts)

        reconcileOnboardingAfterFastPath()
        isFastPathDone = true

        // Populate backup count/storage so the Settings row doesn't read 0 until the user
        // navigates into CloudBackupsView. Deliberately AFTER isFastPathDone: this whole
        // method is awaited by TenraApp.task BEFORE the coordinator is published, so
        // anything left above blocks the first frame. loadBackups() is a synchronous
        // directory scan, and when iCloud backups are enabled it routes through
        // CloudBackupService.resolveICloudDocumentsURL() — documented there as blocking
        // for hundreds of ms on first call. The prepareICloud() prewarm in init() runs at
        // .utility priority and usually loses that race, so the cost landed on MainActor
        // during launch. Nothing on the first frame reads these values.
        Task(priority: .utility) { [weak self] in
            self?.cloudSyncViewModel.loadBackups()
        }
    }

    /// Initialize all ViewModels asynchronously
    /// Should be called once after AppCoordinator is created
    func initialize() async {
        // Prevent double initialization
        guard !isInitialized else {
            return
        }

        isInitialized = true
        PerformanceProfiler.start("AppCoordinator.initialize")

        let t_init_start = CACurrentMediaTime()
        logger.debug("🚀 [INIT] initialize() START — tx count before load: \(self.transactionStore.transactions.count)")

        // 1. Load data and run FRC setup concurrently. FRC.setup() is MainActor-bound
        // but loadData() releases MainActor while its detached fetches run in background;
        // SwiftUI's MainActor schedules frcSetupTask on that idle window, overlapping its
        // 50–200 ms cost with the dominant transaction fetch.
        let frcSetupTask = Task { @MainActor [weak self] in
            self?.transactionPaginationController.setup()
        }
        // Pre-warm the currency rate cache in parallel with loadData(). Skipped
        // if disk-restored cache is already <24h old. Runs on a detached task so
        // it shares no MainActor time with the SwiftUI rendering work that just
        // started rendering the home screen.
        //
        // Capture the freshness snapshot BEFORE kicking off prewarm so we can gate
        // the post-wait `bumpCurrencyRatesVersion()` on whether rates actually
        // changed during this launch (see Phase 5.3 in audit report).
        let ratesFreshBeforePrewarm = CurrencyConverter.currentRatesAreFresh
        let prewarmTask = Task.detached(priority: .userInitiated) {
            await CurrencyConverter.prewarm()
        }
        let t0 = CACurrentMediaTime()
        do {
            try await transactionStore.loadData()
        } catch {
            // Never carry on with whatever part of the data made it into memory: every later
            // step (and any screen) would save it over the store. Show the error screen.
            await frcSetupTask.value
            prewarmTask.cancel()
            let failure = StoreLoadFailure(error: error as NSError)
            logger.critical("Full load failed (\(failure.reference, privacy: .public)): \(failure.details, privacy: .public)")
            PerformanceProfiler.end("AppCoordinator.initialize")
            startupFailure = failure
            return
        }
        let t1 = CACurrentMediaTime()
        logger.debug("📦 [INIT] loadData()            : \(String(format: "%.0f", (t1-t0)*1000))ms — tx:\(self.transactionStore.transactions.count) acc:\(self.transactionStore.accounts.count)")

        // 2. Sync subcategory data and invalidate caches (no array copies)
        syncTransactionStoreToViewModels(batchMode: true)
        let t2 = CACurrentMediaTime()
        logger.debug("🔄 [INIT] syncToViewModels()    : \(String(format: "%.0f", (t2-t1)*1000))ms")

        // 3. Register accounts with BalanceCoordinator only if FastPath didn't already
        // do it for the full set. account.balance is kept accurate by persistIncremental()
        // on every mutation, so re-registering with the same accounts is a no-op that just
        // re-publishes BalanceCoordinator.balances → all AccountCards needlessly re-render.
        let storeAccountIds = Set(transactionStore.accounts.map { $0.id })
        let registeredIds = Set(balanceCoordinator.balances.keys)
        if !storeAccountIds.isSubset(of: registeredIds) {
            await balanceCoordinator.registerAccounts(transactionStore.accounts)
        }
        let t3 = CACurrentMediaTime()
        logger.debug("💰 [INIT] registerAccounts()    : \(String(format: "%.0f", (t3-t2)*1000))ms — skipped:\(storeAccountIds.isSubset(of: registeredIds))")

        // FRC setup was kicked off above in parallel with loadData — wait for it now.
        // The FRC reads CoreData directly via viewContext (independent of TransactionStore),
        // so the two fetches don't share state and overlap cleanly during the loadData await.
        await frcSetupTask.value
        let t4 = CACurrentMediaTime()
        logger.debug("📋 [INIT] paginationCtrl.setup(): \(String(format: "%.0f", (t4-t3)*1000))ms — sections:\(self.transactionPaginationController.sections.count) totalCount:\(self.transactionPaginationController.totalCount)")

        // Mark fully initialized AFTER the FRC is ready — History is accessible instantly.
        // Backfill runs in the background Task below; when it saves, the viewContext
        // (automaticallyMergesChangesFromParent = true) receives the changes automatically
        // and the FRC's controllerDidChangeContent fires → sections rebuild without any
        // extra code on our part.
        isFullyInitialized = true
        // Goals and debts are small and read off the main thread; the Finances cards show them.
        Task { [weak self] in
            await self?.goalStore.load()
            await self?.debtStore.load()
            await self?.assetStore.load()
            // Goals a linked balance carried over the target while their screen was closed.
            await self?.goalStore.refreshAllReached()
            // Due debts and goals behind schedule, now that they are read.
            self?.refreshAssistantInbox()
            // The records are read now: what they opened in Ten's wardrobe.
            await self?.refreshTenWardrobe()
        }
        let t5 = CACurrentMediaTime()
        logger.debug("✅ [INIT] isFullyInitialized=true: total so far \(String(format: "%.0f", (t5-t_init_start)*1000))ms")

        // Yield one render frame so SwiftUI commits the history-link reveal animation
        // BEFORE we hammer MainActor with the rest of the work (prewarm wait, FX bump,
        // deposit reconcile, ledger maturation, insights recompute). Without this
        // yield those mutations can land on the same render cycle as the reveal,
        // causing a visible stutter in the easeOut(0.35) transition.
        // 16ms ≈ one 60fps frame — slightly conservative for the ProMotion 120fps
        // display but cheap enough that the latency cost is unnoticeable.
        try? await Task.sleep(for: .milliseconds(16))

        // 5. Load settings (only if fast path hasn't already loaded them).
        // Wallpaper image decode is intentionally NOT loaded here — SettingsView's
        // own .task handles it lazily when the user navigates there.
        if !isFastPathStarted {
            await settingsViewModel.loadSettingsOnly()
        }
        // Defensive: ensure the store's base currency matches settings even if the
        // fast path was skipped (it loads settings only above in that case).
        transactionStore.baseCurrency = settingsViewModel.settings.baseCurrency

        PerformanceProfiler.end("AppCoordinator.initialize")

        // Wait for the pre-warm fetch (started in parallel with loadData()) to
        // finish so the first insights recompute uses fresh KZT-pivot rates.
        // Cap the wait to keep startup responsive even if the network is slow:
        // if rates haven't landed in 2.5s, fire insights with whatever cache we
        // have and let the recompute trigger again on the rate-store update.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await prewarmTask.value }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(2500))
            }
            await group.next()
            group.cancelAll()
        }
        let t6 = CACurrentMediaTime()
        logger.debug("💱 [INIT] currency prewarm wait : \(String(format: "%.0f", (t6-t5)*1000))ms — fresh:\(CurrencyConverter.currentRatesAreFresh)")

        // Bump rate version only when prewarm actually moved the rate cache —
        // i.e. when the disk-restored cache was cold/stale at launch and prewarm
        // brought new data. If rates were already fresh at start, prewarm is a
        // documented no-op (`CurrencyConverter.prewarm()` returns early on
        // `hasFreshRates`), so bumping here would invalidate every FX-dependent
        // cache (TransactionsVM, Insights) for no reason — and triggers a wave
        // of re-renders right when the home screen has just settled.
        //
        // Future rate changes (manual refresh, late provider response) are
        // handled by `startObservingCurrencyRateChanges()` below, so we don't
        // lose any reactivity by gating this initial bump.
        if !ratesFreshBeforePrewarm {
            transactionStore.bumpCurrencyRatesVersion()
            transactionsViewModel.invalidateCaches()
        }

        // Post any deposit interest that came due while the app was closed. This used to
        // run only when a deposit screen appeared, so interest could be late if the user
        // didn't open it on the posting day. Idempotent — posts nothing when nothing is due.
        // Runs before the recalc below so newly-posted interest is folded into balances.
        await reconcileDepositsOnLaunch()

        // Maturation + one-time repair: if the day advanced since the last run (or this
        // is the first launch after update), recompute realized balances/aggregates so
        // newly-matured future transactions are folded in and any pre-existing drift is
        // healed. Runs after the prewarm wait so multi-currency conversion uses fresh FX.
        await transactionStore.recalculateLedgerIfDayChanged()

        #if DEBUG
        // Screenshot demo: seeded Account.balance values are placeholders — fold the
        // seeded transactions into real balances via the canonical full recalc once
        // (tiny dataset, so the all-accounts rescan is cheap here).
        if ScreenshotDemoMode.isActive {
            transactionsViewModel.recalculateAccountBalances()
        }
        #endif

        // Insights recompute — non-essential for first frame; debounced internally.
        insightsViewModel.invalidateAndRecompute()

        // Date section key backfill — runs on a bg CoreData context, doesn't touch MainActor.
        Task(priority: .background) { [weak self] in
            await self?.backfillDateSectionKeysIfNeeded()
        }

        // One-time migration: flip orientation of legacy loan-payment transactions.
        // Runs on MainActor because TransactionStore is MainActor-bound. Idempotent —
        // gated by UserDefaults flag; safe to no-op on every subsequent launch.
        Task { [weak self] in
            await self?.flipLoanPaymentOrientationIfNeeded()
        }

        // Purge persistent history older than 7 days — prevents unbounded DB growth.
        // Runs on a bg CoreData context (see CoreDataStack.purgeHistory).
        Task(priority: .background) {
            CoreDataStack.shared.purgeHistory(olderThan: 7)
        }

        // Keep reconciling on any FX-rate change after the initial prewarm bump above.
        startObservingCurrencyRateChanges()
        // Recompute Insights when categories/budgets change — e.g. a newly added budget
        // should immediately count toward the health score's budget-adherence component
        // instead of reading "not configured" until the next launch.
        startObservingCategoryChanges()
        // Recompute Insights when accounts change (add/edit/delete, includeInBalance toggle,
        // balance/currency edit). balance-runway / projected-balance / emergency-fund /
        // wealth-breakdown and the health-score totalBalance all derive from accounts, and
        // previously stayed stale until an unrelated tx/FX/category mutation (cache audit #5).
        startObservingAccountChanges()
    }

    /// The error screen's retry after a failed full load: clears the failure, so the root shows
    /// the app again and ContentView's `.task` runs `initialize()` once more.
    func retryAfterStartupFailure() {
        guard startupFailure != nil else { return }
        startupFailure = nil
        isInitialized = false
    }

    // MARK: - Private Methods

    /// The date and amount formats changed (Settings › Dates and amounts, or the phone's region). The
    /// snapshot (`FormatSettings.snapshot`, `AppCalendar`) is already the new one; this carries
    /// it everywhere text is written ahead of time. The screens rebuild on
    /// `formatSettings.version` (the tab roots, MainTabView's calendar), the time filter in
    /// TenraApp.
    private func formatsDidChange(_ formats: ResolvedFormats) {
        // DesignKit's amounts and its dates (FormattedAmountText, the calendars, the pickers).
        DesignKitBridge.apply(formats)
        // The signals already scheduled get the text of the first pass that starts from here on,
        // never that of a pass already running in the old formats (InsightsViewModel).
        insightsViewModel.rewritePendingSignalsWithNextPass()
        formatsRefresh.request(())
    }

    /// What a format change rebuilds ahead of time, one run at a time: changes made during a
    /// run collapse into one more (CoalescingTask).
    @ObservationIgnored private lazy var formatsRefresh = CoalescingTask<Void> { [weak self] _ in
        await self?.rebuildFormattedText()
    }

    /// Returns once the rebuild a format change started is over, and any run it queued (tests:
    /// the rebuild writes Ten's inbox, the widget snapshot and the reminders).
    func waitUntilFormatsRefreshIdle() async {
        await formatsRefresh.waitUntilIdle()
    }

    private func rebuildFormattedText() async {
        // Ten's kept messages (Home's "Ten writes"), each from its own values, at once; one kept
        // before the values existed takes today's message with its key, if there is one.
        AssistantInbox.shared.rewriteTexts(from: assistantNoticeCandidates(now: Date()))
        // Insight text is formatted when computed: a pass now, Analytics on screen or not
        // (`invalidateAndRecompute` would wait for it). The pass reschedules the weekly digest
        // and hands the pending signals their new text.
        await insightsViewModel.refreshInsightsAndWait()
        // The same for today's insight messages kept before the values, from the pass's own.
        AssistantInbox.shared.rewriteTexts(from: insightsViewModel.assistantNotices(now: Date()))
        // The subscriptions' reminders carry their amounts.
        await transactionStore.rescheduleSubscriptionNotifications()
        // The widgets: a fresh snapshot carrying the formats; the store reloads the timelines
        // itself when the file changed.
        await WidgetSnapshotBuilder.refresh(coordinator: self)
    }

    /// Observe the single FX-rate notifier so EVERY rate change — a late prewarm landing
    /// (past the 2.5s wait), a manual refresh, or a second provider response — bumps the
    /// store's currency version. That reconciles FX-stale aggregates and refreshes Insights;
    /// previously only the one post-prewarm bump did this, so late rates left multi-currency
    /// aggregates/insights stale until the next launch (M-9). Re-arms after each change.
    private func startObservingCurrencyRateChanges() {
        withObservationTracking {
            _ = CurrencyRatesNotifier.shared.version
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let didHealStaleAggregates = self.transactionStore.bumpCurrencyRatesVersion()
                self.transactionsViewModel.invalidateCaches()
                self.insightsViewModel.invalidateAndRecompute()
                self.startObservingCurrencyRateChanges()  // re-arm before any async work
                // Cached balances for cross-currency accounts were computed at the
                // old/cold rate. Aggregates self-healed in bumpCurrencyRatesVersion;
                // the balance cache must heal on the same trigger (cache audit #1).
                if didHealStaleAggregates {
                    await self.balanceCoordinator.recalculateAll(
                        accounts: self.transactionStore.accounts,
                        transactions: self.transactionStore.transactions
                    )
                }
            }
        }
    }

    /// Observe category mutations (add/edit/delete, including budget changes) so the
    /// Insights feed — notably the budget-adherence health component — recomputes without
    /// waiting for the next launch. Re-arms after each change.
    private func startObservingCategoryChanges() {
        withObservationTracking {
            _ = transactionStore.categoriesMutationVersion
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.insightsViewModel.invalidateAndRecompute()
                self.startObservingCategoryChanges()  // re-arm for the next change
            }
        }
    }

    /// Observe account mutations (add/edit/delete, includeInBalance toggle, balance/currency
    /// edit) so balance-derived Insights recompute without waiting for the next launch.
    /// Tracks the observable `accounts` array — account CRUD replaces elements there.
    /// Balance recalcs flow through BalanceCoordinator, not this array, so this does NOT
    /// fire on every per-tx balance write. Re-arms after each change.
    private func startObservingAccountChanges() {
        withObservationTracking {
            _ = transactionStore.accounts
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.insightsViewModel.invalidateAndRecompute()
                self.startObservingAccountChanges()  // re-arm for the next change
            }
        }
    }

    /// Reconcile all deposits at launch so interest that came due while the app was
    /// closed is posted promptly (previously only happened when a deposit view appeared).
    /// Collects the generated `.depositInterestAccrual` transactions and persists them
    /// through the standard pipeline, which updates the deposit balance incrementally.
    private func reconcileDepositsOnLaunch() async {
        guard transactionStore.accounts.contains(where: { $0.isDeposit }) else { return }
        var created: [Transaction] = []
        depositsViewModel.reconcileAllDeposits(
            allTransactions: transactionStore.transactions,
            onTransactionCreated: { created.append($0) }
        )
        guard !created.isEmpty else { return }
        do {
            // One bulk event: single CoreData batch insert + single FRC rebuild.
            // The previous per-tx add() ran insertTransaction's performAndWait on the
            // main thread once per posted interest day — a visible stall after a
            // multi-day absence with several deposits.
            try await transactionStore.addBatch(created)
        } catch {
            // addBatch rejects the whole batch if one tx fails validation — retry
            // individually so one bad tx can't drop the rest (CSV import precedent).
            for tx in created {
                _ = try? await transactionStore.add(tx)
            }
        }
    }

    /// REMOVED: setupViewModelObservers() - not needed with @Observable
    /// @Observable automatically notifies SwiftUI of changes, no manual propagation needed

    // MARK: - CoreData v3 Migration Backfill

    /// UserDefaults key that records whether the one-time dateSectionKey backfill has
    /// completed for every record in the database.  Once set, `backfillDateSectionKeysIfNeeded`
    /// returns in ~0ms without touching CoreData at all.
    ///
    /// Root-cause note: before batchInsertTransactions was fixed (2026-02-24),
    /// NSBatchInsertRequest bypassed willSave() and left dateSectionKey = nil on every
    /// CSV-imported transaction.  This caused the 747ms backfill to run on every launch.
    /// With the batch-insert fix in place new records always have dateSectionKey set;
    /// this flag lets existing databases skip the expensive COUNT query after the
    /// one-time migration completes.
    private static let backfillCompletedKey = "dateSectionKey_v3_backfill_complete"

    /// One-time backfill: populates `dateSectionKey` for all TransactionEntity records
    /// whose value is nil or empty (first launch after upgrading to CoreData model v3,
    /// where `dateSectionKey` became a stored attribute instead of transient, AND for
    /// records imported via NSBatchInsertRequest before the 2026-02-24 fix).
    ///
    /// Fast-path (0ms): skipped entirely if the UserDefaults completion flag is set.
    /// Medium-path (~5ms): flag not set, but COUNT query returns 0 → sets flag and returns.
    /// Slow-path (one-time, ~700ms for 19k records): backfills all records, then sets flag.
    ///
    /// Runs in a background Task so it does NOT block `isFullyInitialized`.
    /// When the background context saves, `viewContext.automaticallyMergesChangesFromParent`
    /// merges the updated keys and the FRC's `controllerDidChangeContent` rebuilds sections.
    private func backfillDateSectionKeysIfNeeded() async {
        // Zero-cost fast-path: skip the expensive background context creation entirely
        // once we know every record in the database has a dateSectionKey.
        if UserDefaults.standard.bool(forKey: Self.backfillCompletedKey) {
            logger.debug("🗝️  [BACKFILL] skipped — completion flag set (0ms)")
            return
        }

        let stack = CoreDataStack.shared
        let context = stack.newBackgroundContext()
        let completedKey = Self.backfillCompletedKey

        await context.perform {
            // Check: are there any records without a section key?
            let countRequest = NSFetchRequest<NSNumber>(entityName: "TransactionEntity")
            countRequest.resultType = .countResultType
            countRequest.predicate = NSPredicate(
                format: "dateSectionKey == nil OR dateSectionKey == ''"
            )
            guard let needsBackfill = try? context.count(for: countRequest) else { return }

            guard needsBackfill > 0 else {
                // All records already have dateSectionKey — set the flag so future
                // launches skip this background-context round-trip entirely.
                // UserDefaults.set() is thread-safe; no main-queue dispatch needed.
                UserDefaults.standard.set(true, forKey: completedKey)
                return
            }

            // Fetch entities that need backfilling in large batches.
            // returnsObjectsAsFaults = false prefaults the batch so `date` is
            // immediately available without an extra SQL round-trip per object.
            let fetchRequest = TransactionEntity.fetchRequest()
            fetchRequest.predicate = NSPredicate(
                format: "dateSectionKey == nil OR dateSectionKey == ''"
            )
            fetchRequest.fetchBatchSize = 500
            fetchRequest.returnsObjectsAsFaults = false

            guard let entities = try? context.fetch(fetchRequest) else { return }

            for entity in entities {
                let key = entity.date.map {
                    TransactionSectionKeyFormatter.string(from: $0)
                } ?? "0000-00-00"
                entity.dateSectionKey = key
            }

            if (try? context.save()) != nil {
                // Mark complete so the next launch skips this entirely.
                // UserDefaults.set() is thread-safe; call directly on the background queue.
                UserDefaults.standard.set(true, forKey: completedKey)
            }
        }
    }

    // MARK: - Loan Payment Orientation Flip Migration

    /// UserDefaults key gating the one-time orientation flip for loan-payment transactions.
    /// Pre-flip convention: `accountId = LOAN, targetAccountId = SOURCE bank`.
    /// Post-flip convention: `accountId = SOURCE bank, targetAccountId = LOAN`
    /// (mirrors `.expense` semantics so UI lookups treat the bank as the user-facing
    /// "from" account).
    private static let loanOrientationFlipKey = "tenra.migration.loanOrientationFlip.v1"

    /// One-time migration: rewrites every existing `.loanPayment` / `.loanEarlyRepayment`
    /// transaction so `accountId` points at the source bank and `targetAccountId` points
    /// at the loan. Detects pre-flip rows by checking whether `accountId` resolves to a
    /// loan account; rows already in the new orientation are skipped, so the migration
    /// is safe to re-run if the flag is ever cleared.
    private func flipLoanPaymentOrientationIfNeeded() async {
        if UserDefaults.standard.bool(forKey: Self.loanOrientationFlipKey) {
            return
        }

        let candidates = transactionStore.transactions.filter {
            $0.type == .loanPayment || $0.type == .loanEarlyRepayment
        }

        var flippedCount = 0
        for tx in candidates {
            // Skip rows already in post-flip orientation:
            // accountId either nil (orphaned) or pointing at a non-loan account.
            guard let accId = tx.accountId,
                  let acc = transactionStore.accountById[accId],
                  acc.isLoan else {
                continue
            }

            let flipped = Transaction(
                id: tx.id,
                date: tx.date,
                description: tx.description,
                amount: tx.amount,
                currency: tx.currency,
                convertedAmount: tx.convertedAmount,
                type: tx.type,
                category: tx.category,
                subcategory: tx.subcategory,
                accountId: tx.targetAccountId,
                targetAccountId: tx.accountId,
                accountName: tx.targetAccountName,
                targetAccountName: tx.accountName,
                targetCurrency: tx.targetCurrency,
                targetAmount: tx.targetAmount,
                recurringSeriesId: tx.recurringSeriesId,
                recurringOccurrenceId: tx.recurringOccurrenceId,
                createdAt: tx.createdAt,
                isOneOff: tx.isOneOff
            )
            do {
                try await transactionStore.update(flipped)
                flippedCount += 1
            } catch {
                logger.error("⚠️ [LOAN-FLIP] failed to flip \(tx.id): \(error.localizedDescription)")
            }
        }

        UserDefaults.standard.set(true, forKey: Self.loanOrientationFlipKey)
        if flippedCount > 0 {
            logger.debug("🔄 [LOAN-FLIP] migrated \(flippedCount) loan transactions to new orientation")
            transactionsViewModel.recalculateAccountBalances()
        }
    }

    /// Lightweight sync — invalidates caches and triggers insights recompute.
    /// ViewModels read directly from TransactionStore via computed properties.
    /// - Parameter batchMode: When true, skips insights recompute (for CSV imports, bulk operations)
    func syncTransactionStoreToViewModels(batchMode: Bool = false) {
        self.transactionsViewModel.invalidateCaches()

        // Sync subcategory data to CategoriesViewModel (not yet computed properties)
        self.categoriesViewModel.syncCategoriesFromStore()

        // Invalidate insights cache and schedule background recompute
        if !batchMode {
            self.insightsViewModel.invalidateAndRecompute()
        }
    }
}
