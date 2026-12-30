//
//  AssistantView.swift
//  Tenra
//
//  The assistant's home, the action tab's page (docs/domains/assistant.md §1, §9): Ten in the
//  middle of the screen, large, with its greeting and one card under it: a message Ten wrote
//  first (the same card as on Home), else the insight that matters most now, else the way to
//  automatic capture. Over the field one row of chips: "Record", "Ask" and
//  "How to", the last two opening their ready-made questions in the same row. The latest
//  chats are a page of their own, behind the button at the top (owner's choice, 2026-11-13:
//  variant A of the canvas with the card of B). Whatever goes from here
//  starts a new chat, pushed as a page of its own (AssistantChatView): a question, a voice
//  message, an attachment, "Go through it" on a message Ten wrote on Home
//  (AssistantNoticesSection), a file opened in Tenra. "Ask Ten" on another screen
//  (AssistantEntryPoints) opens a new, empty chat with questions about that screen over its
//  field. A chat in the list opens again; a long press deletes it. The chat open last stays
//  at the top of the list, written or not.
//
//  Nothing leaves the phone before the person agrees: the first question opens the consent
//  sheet (App Review 5.1.2(i)) and goes once they turn the cloud mode on; a plain record is
//  drafted on the phone and needs none (FastPath).
//
//  The field carries what used to sit behind "+" (§7): the paperclip's menu attaches a
//  receipt (scanner or photos) or a statement (PDF, or CSV into its own import flow), read on
//  the phone into a summary card (AssistantAttachmentSources, AssistantAttachmentCard); the
//  microphone (while the field is empty) opens the voice sheet, whose words go as a message
//  (AssistantVoiceSheet).
//

import SwiftUI

/// A page on the assistant's stack.
enum AssistantPage: Hashable {
    /// The open chat (AssistantViewModel's thread).
    case chat
    /// What Ten wears (AssistantWardrobeView), from the hanger at the top right.
    case wardrobe
    /// The latest chats, from the bubble at the top right.
    case chats
}

struct AssistantView: View {
    let model: AssistantViewModel

    @Environment(PremiumManager.self) private var premium
    @Environment(AppCoordinator.self) private var coordinator
    @State private var path = NavigationPath()
    @State private var draft = ""
    @State private var showingVoice = false
    @State private var attachmentSource: AssistantAttachmentSource?
    @State private var readingAttachment = false
    /// How far a statement being read has got (0...1), for Ten's light.
    @State private var readingProgress: Double?
    @State private var attachmentError: String?
    /// Questions about the screen the assistant was opened from.
    @State private var topicQuestions: [String] = []
    /// The home's own cards the person hid on this visit (an insight's, the capture card).
    @State private var hiddenCards: Set<String> = []
    /// The questions open in the row over the field; nil shows the three chips.
    @State private var homeMode: HomeMode?
    @State private var showingPaywall = false
    @State private var showingConsent = false
    /// What waits for the cloud consent.
    @State private var awaitingConsent: Start?
    @AppStorage(AssistantMetrics.consentKey) private var hasConsent = false
    /// The server refused this country (AssistantRegion): no ready-made questions then.
    @AppStorage(AssistantRegion.outOfRegionKey) private var outOfRegionAt: Double = 0
    @FocusState private var composerFocused: Bool
    // Ten's lines and gestures on the home (AssistantChatter).
    @AppStorage(AssistantChatter.enabledKey) private var chatterOn = true
    @AppStorage(AssistantChatter.greetedDayKey) private var greetedDay = ""
    @State private var daydreams = AssistantDaydreams.neutral
    @State private var thoughts: [String] = []
    @State private var speech: CreatureSpeech?
    @State private var gesture: CreatureGesture = .wave
    @State private var gestureCount = 0
    @State private var taps: [Date] = []
    @State private var tapCount = 0
    /// Which line comes next; a visit starts anywhere, so not always with the same one.
    @State private var tapLineTurn = Int.random(in: 0..<60)
    @State private var companionTurn = Int.random(in: 0..<60)
    @State private var lastLine = Date.distantPast

    /// What the chips over the field open.
    enum HomeMode: Equatable {
        /// Questions about the person's money and plans.
        case ask
        /// How to do things in Tenra, starting with what is not set up yet.
        case howTo
    }

    /// What starts a new chat and needs the cloud.
    enum Start: Equatable {
        case question(String, spoken: Bool)
        case notice(AssistantNotice)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                greeting
                    .screenPadding()
                    .padding(.vertical, AppSpacing.lg)
            }
            // A new date or amount format rebuilds the root, not the stack: a chat stays open
            // (TabViews).
            .id(coordinator.formatSettings.version)
            .scrollDismissesKeyboard(.interactively)
            // A tap anywhere puts the keyboard away (buttons still work).
            .simultaneousGesture(TapGesture().onEnded { composerFocused = false })
            // Named: built with Xcode 27 the edge as it comes is hard (DesignKit 5.1.0).
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .safeAreaBar(edge: .bottom) {
                AssistantComposerBar(
                    model: model,
                    draft: $draft,
                    focus: $composerFocused,
                    readingAttachment: readingAttachment,
                    attachmentError: attachmentError,
                    onAttach: { source in
                        attachmentError = nil
                        attachmentSource = source
                    },
                    onVoice: { showingVoice = true },
                    onPaywall: { showingPaywall = true },
                    onSend: { start(.question(draft, spoken: false)) },
                    suggestions: homeChips,
                    onSuggestion: { tappedChip($0) }
                )
            }
            .navigationTitle(String(localized: "tab.assistant"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The latest chats, once there is one.
                if !chats.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink(value: AssistantPage.chats) {
                            Label(String(localized: "assistant.recent"), symbol: "bubble.left.and.text.bubble.right")
                                .labelStyle(.iconOnly)
                        }
                    }
                }
                // Ten's wardrobe: what it wears and what is still to open. A dot while
                // something opened that the wardrobe has not shown yet.
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: AssistantPage.wardrobe) {
                        Image(symbol: "hanger")
                            .overlay(alignment: .topTrailing) {
                                if coordinator.tenWardrobe.hasUnseen {
                                    Circle()
                                        .fill(AppColors.accent)
                                        .frame(width: AppSpacing.sm, height: AppSpacing.sm)
                                        .offset(x: AppSpacing.xs, y: -AppSpacing.xxs)
                                }
                            }
                            .accessibilityLabel(coordinator.tenWardrobe.hasUnseen
                                ? String(localized: "assistant.wardrobe.titleNew")
                                : String(localized: "assistant.wardrobe.title"))
                    }
                }
            }
            .navigationDestination(for: AssistantPage.self) { page in
                switch page {
                case .chat: AssistantChatView(model: model, wardrobe: coordinator.tenWardrobe, reportTransport: coordinator.feedbackTransport)
                case .wardrobe: AssistantWardrobeView()
                case .chats: chatsPage
                }
            }
            .navigationDestination(for: AssistantRoute.self) { route in
                AssistantDestinationView(route: route)
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            // A capsule or an action in Ten's text (AssistantInlineTokens) opens its screen here.
            guard url.scheme?.lowercased() == AgentInlineReference.scheme else { return .systemAction }
            if let route = AssistantInlineTokens.route(for: url, store: coordinator.transactionStore) {
                path.append(route)
            }
            return .handled
        })
        .softScrollEdges()
        .assistantAttachmentSources(
            source: $attachmentSource,
            reading: $readingAttachment,
            progress: $readingProgress,
            takesHandedOverFiles: true,
            onRead: { attachment, summary in
                HapticManager.success()
                // An attachment from here, or a file opened in Tenra, starts a chat of its own.
                if !model.isBusy { model.reset() }
                model.attach(attachment, summary: summary)
                showChat()
            },
            onFailure: { message in
                HapticManager.error()
                attachmentError = message
            }
        )
        .assistantConsent(
            isPresented: $showingConsent,
            onAllow: {
                if let pending = awaitingConsent {
                    awaitingConsent = nil
                    start(pending)
                }
            },
            onDecline: { awaitingConsent = nil }
        )
        .paywallSheet(isPresented: $showingPaywall, source: .assistant, onUnlocked: {
            model.refreshAllowance()
        })
        .sheet(isPresented: $showingVoice) {
            AssistantVoiceSheet { start(.question($0, spoken: true)) }
        }
        .onAppear {
            model.refreshAllowance()
            ActivationAttributes.noteTenOpened()
        }
        .task { await model.restore() }
        // Back on the home: the chat just left is in the list.
        .onChange(of: path.isEmpty) { _, isHome in
            if isHome { Task { await model.refreshRecent() } }
        }
        .onChange(of: premium.isPro) { model.refreshAllowance() }
        // "Ask Ten" on a screen: a new chat, its questions about that screen over the field
        // (nothing goes before the person picks one or types). While a reply is still coming
        // its chat cannot be left: the home offers the questions instead.
        .onChange(of: coordinator.assistantTopic, initial: true) { _, topic in
            guard topic != nil, let topic = coordinator.consumeAssistantTopic() else { return }
            if case .question(let text) = topic {
                // A reply still coming keeps its chat: the question waits on the home.
                guard !model.isBusy else {
                    path = NavigationPath()
                    topicQuestions = [text]
                    return
                }
                start(.question(text, spoken: false))
                return
            }
            if model.startChat(suggesting: topic.questions) {
                topicQuestions = []
                draft = ""
                showChat()
            } else {
                path = NavigationPath()
                topicQuestions = topic.questions
            }
        }
        // A one-tap action on a message Ten wrote: its draft, made on the phone, in a new chat.
        .onChange(of: coordinator.pendingNoticeAction, initial: true) { _, notice in
            guard notice != nil, let notice = coordinator.consumePendingNoticeAction() else { return }
            Task { await act(on: notice) }
        }
        // "Go through it" on Home.
        .onChange(of: coordinator.pendingNotice, initial: true) { _, notice in
            guard notice != nil, let notice = coordinator.consumePendingNotice() else { return }
            start(.notice(notice))
        }
    }

    // MARK: - Pieces

    private var greeting: some View {
        VStack(spacing: AppSpacing.lg) {
            ParticleCreature(mood: AssistantMetrics.mood(for: model, reading: readingAttachment ? readingProgress ?? 0 : nil),
                             isInteractive: true,
                             speech: chatterOn ? speech : nil,
                             accessories: coordinator.tenWardrobe.outfit())
                .creatureGesture(gesture, trigger: gestureCount)
                // A life of its own (DesignKit 4.11): it looks round, stretches, dozes off when
                // left alone and, while "Ten chats" is on, daydreams of what is on the person's
                // mind (AssistantDaydreams).
                .creatureAmbience(CreatureAmbience(dozesAfter: AssistantMetrics.dozesAfter,
                                                   daydreams: chatterOn ? daydreams : [],
                                                   thoughts: chatterOn ? thoughts : []))
                // Tapped, or something happened to the piggy bank beside it.
                .onCreatureEvent { react(to: $0) }
                // Its eyes look to the side the phone dips to (DesignKit 5.3.0).
                .creatureFollowsTilt()
                .task { await refreshDaydreams() }
                .frame(width: AssistantMetrics.heroMascot, height: AssistantMetrics.heroMascot)
                // Room over Ten for its words.
                .padding(.top, AssistantMetrics.speechRoom)
                // A moment after the screen settles, and once the chats are known.
                .task {
                    try? await Task.sleep(for: AssistantMetrics.greetingDelay)
                    guard !Task.isCancelled else { return }
                    let greeted = greet()
                    await dropCoin(after: greeted ? AssistantMetrics.coinAfterGreeting : .zero)
                }
                // The card under the greeting reads the insights, which are computed when
                // Analytics shows: here too, when this screen comes first.
                .task {
                    if coordinator.insightsViewModel.insights.isEmpty {
                        coordinator.insightsViewModel.refreshInsights()
                    }
                }
            Text(String(localized: "assistant.greeting.title"))
                .font(AppTypography.h3)
                .foregroundStyle(AppColors.Text.primary)
            Text(String(localized: "assistant.greeting.message"))
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
                .multilineTextAlignment(.center)
            // One card under the greeting, always when there is anything to say: what Ten wrote
            // first (its card, "Go through it" starts the chat), else the insight that matters
            // most now, else the way to entries that record themselves.
            if hasNotice {
                AssistantNoticesSection()
            } else if let notice = insightCard {
                AssistantNoticeCard(
                    notice: notice,
                    onAsk: {
                        HapticManager.light()
                        start(.notice(notice))
                    },
                    onHide: { hiddenCards.insert(notice.id) }
                )
                .id(notice.id)
                .transition(.opacity)
            } else if showsCaptureCard {
                AutoCaptureSetupCard(
                    onSetUp: {
                        HapticManager.light()
                        start(.question(String(localized: "assistant.howto.capture"), spoken: false))
                    },
                    onHide: { hiddenCards.insert(Self.captureCardID) }
                )
                .transition(.opacity)
            }
            if showsDemoQuestions {
                SuggestionChips(presets, systemImage: "sparkles", layout: .wrap) {
                    start(.question($0, spoken: false))
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("assistant.presets")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private static let captureCardID = "home:capture"

    /// The insight that matters most now, written as a message of Ten's: the card the home shows
    /// when Ten wrote nothing first. Problems come before good news; one the person hid on this
    /// visit gives way to the next. Never posted to the inbox.
    private var insightCard: AssistantNotice? {
        guard AssistantAvailability.isAvailable,
              !AssistantRegion.isOutOfRegion(markedAt: outOfRegionAt, now: Date()) else { return nil }
        let rank: [InsightSeverity: Int] = [.critical: 0, .warning: 1, .positive: 2, .neutral: 3]
        let insight = coordinator.insightsViewModel.insights
            .filter { !hiddenCards.contains("home:\($0.id)") }
            .min { (rank[$0.severity] ?? 4, $0.id) < (rank[$1.severity] ?? 4, $1.id) }
        guard let insight else { return nil }
        return AssistantNotice(
            id: "home:\(insight.id)",
            kind: .signal,
            title: insight.title,
            body: InsightSignalService.notificationBody(for: insight),
            hiddenBody: InsightSignalService.hiddenNotificationBody(for: insight),
            mood: insight.severity == .positive ? .happy : insight.severity == .neutral ? .idle : .concerned,
            question: String(format: String(localized: "assistant.notice.ask"), insight.title),
            insightId: insight.id,
            createdAt: Date()
        )
    }

    /// Nothing to say about the money yet, and no payment has recorded itself: the way there.
    private var showsCaptureCard: Bool {
        !WalletCaptureStore.shared.hasEverCaptured && !hiddenCards.contains(Self.captureCardID)
    }

    /// A message Ten wrote waits unread (what AssistantNoticesSection shows).
    private var hasNotice: Bool {
        guard AssistantAvailability.isAvailable else { return false }
        let subjects = coordinator.assistantNoticeSubjects
        return AssistantInbox.shared.unread.contains { subjects?.contains($0) ?? true }
    }

    /// The row over the field: questions about the screen Ten was asked from, else the three
    /// chips, else the questions one of them opened (the first chip goes back). Where the cloud
    /// does not answer there are no questions to offer.
    private var homeChips: [String] {
        if showsDemoQuestions { return [] }
        if !topicQuestions.isEmpty { return topicQuestions }
        guard !AssistantRegion.isOutOfRegion(markedAt: outOfRegionAt, now: Date()) else { return [] }
        switch homeMode {
        case nil:
            return [Self.chipRecord, Self.chipAsk, Self.chipHowTo]
        case .ask?:
            return [Self.chipBack] + Self.moneyQuestions
        case .howTo?:
            return [Self.chipBack] + howToQuestions
        }
    }

    private func tappedChip(_ chip: String) {
        if !topicQuestions.isEmpty {
            start(.question(chip, spoken: false))
            return
        }
        switch chip {
        case Self.chipRecord: composerFocused = true
        case Self.chipAsk: homeMode = .ask
        case Self.chipHowTo: homeMode = .howTo
        case Self.chipBack: homeMode = nil
        default:
            homeMode = nil
            start(.question(chip, spoken: false))
        }
    }

    private static var chipRecord: String { String(localized: "assistant.home.record") }
    private static var chipAsk: String { String(localized: "assistant.home.ask") }
    private static var chipHowTo: String { String(localized: "assistant.home.howTo") }
    private static var chipBack: String { String(localized: "assistant.home.back") }

    /// The latest chats as a page of their own.
    private var chatsPage: some View {
        ScrollView {
            recentChats
                .screenPadding()
                .padding(.vertical, AppSpacing.lg)
        }
        .navigationTitle(String(localized: "assistant.recent"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The screenshot capture's own questions stand in for the topics (ScreenshotDemoTransport).
    private var showsDemoQuestions: Bool {
        #if DEBUG
        return ScreenshotDemoMode.isActive
        #else
        return false
        #endif
    }

    // MARK: - Ten's lines

    private func play(_ next: CreatureGesture) {
        gesture = next
        gestureCount += 1
    }

    /// What Ten daydreams of: the next payment, the goal closest to done, rising spending, a
    /// debt coming due (AssistantDaydreams), from the stores as they are when the home appears.
    private func refreshDaydreams() async {
        let goals = coordinator.goalStore
        let debts = coordinator.debtStore
        await goals.load()
        await debts.load()
        let store = coordinator.transactionStore
        let payments = store.recurringSeries
            .filter { $0.isActive && (!$0.isSubscription || $0.subscriptionStatus == .active) }
            .compactMap { series in
                store.nextChargeDate(for: series.id).map { AssistantDaydreams.Payment(icon: series.iconSource, date: $0) }
            }
        let goalItems = goals.goals.map { goal in
            AssistantDaydreams.Goal(
                icon: goal.iconSource,
                progress: goal.targetAmount > 0 ? goals.saved(for: goal) / goal.targetAmount : 0,
                reachedAt: goal.reachedAt
            )
        }
        let rising = coordinator.insightsViewModel.insights.contains {
            $0.type == .spendingSpike || $0.type == .categoryTrend
        }
        let due = debts.debts.compactMap { $0.isSettled ? nil : $0.dueDate }
        let wardrobe = coordinator.tenWardrobe
        daydreams = AssistantDaydreams.symbols(
            payments: payments, goals: goalItems, spendingRising: rising, debtDueDates: due,
            character: AssistantDaydreams.pictures(look: wardrobe.look, wearing: wardrobe.outfit()), now: .now
        )
        thoughts = AssistantChatter.thoughts(look: wardrobe.look, at: .now)
    }

    /// Says a line with what Ten does with it; a turn tells the same words apart.
    private func say(_ line: TenLine, turn: Int) {
        lastLine = .now
        speech = CreatureSpeech(line.text, emotion: .joy, id: "line-\(turn)")
        if let gesture = line.gesture { play(gesture) }
    }

    /// Once a day: the greeting of the hour or of Ten's look, or, while there are no chats, a hint
    /// pointing at the ready-made questions under Ten. True when it greeted.
    private func greet() -> Bool {
        let today = AssistantChatter.dayKey(.now)
        guard greetedDay != today else { return false }
        greetedDay = today
        lastLine = .now
        if chats.isEmpty {
            speech = AssistantChatter.askMe
            play(.point(.down))
        } else {
            let line = AssistantChatter.greeting(at: .now, look: coordinator.tenWardrobe.look)
            speech = AssistantChatter.speech(greeting: line, at: .now)
            if let gesture = line.gesture { play(gesture) }
        }
        return true
    }

    /// A coin for money put towards a goal since the home was last open (TenSavings): into the piggy
    /// bank beside Ten, else Ten shows it.
    private func dropCoin(after pause: Duration) async {
        // Before the balances are read every goal would seem to grow.
        guard coordinator.isFullyInitialized else { return }
        await coordinator.goalStore.load()
        try? await Task.sleep(for: pause)
        // Left before the coin: the next visit still has it.
        guard !Task.isCancelled, coordinator.goalStore.isLoaded,
              TenSavings.noteVisit(coordinator.goalStore.exactlySaved) else { return }
        let sign = Formatting.currencySymbol(for: coordinator.transactionsViewModel.appSettings.baseCurrency)
        // The coin holds one character ("₸", "$"), not "R$" or "CHF".
        play(.coin(sign.count == 1 ? sign : "+"))
    }

    /// What happened to Ten or to who is beside it.
    private func react(to event: CreatureEvent) {
        switch event {
        case .tapped:
            tappedTen()
        case .petted(let thing):
            guard Date.now.timeIntervalSince(lastLine) >= AssistantChatter.tapLineGap else { return }
            tell(AssistantWardrobe.entry(thing)?.companion?.petted)
        case .sneezed(let thing):
            // Not over a line being said.
            guard Date.now.timeIntervalSince(lastLine) >= AssistantChatter.quietGap else { return }
            tell(AssistantWardrobe.entry(thing)?.companion?.sneezed)
        case .caughtCoin(let thing):
            tell(AssistantWardrobe.entry(thing)?.companion?.caughtCoin)
        }
    }

    /// One of these lines, by turns.
    private func tell(_ lines: [TenLine]?) {
        guard let lines, !lines.isEmpty else { return }
        companionTurn += 1
        say(AssistantChatter.line(companionTurn, of: lines), turn: 1000 + companionTurn)
    }

    /// A line about every other tap, two seconds apart at least; three quick taps make Ten dizzy.
    private func tappedTen() {
        let now = Date.now
        taps = taps.filter { now.timeIntervalSince($0) < AssistantChatter.dizzyWindow } + [now]
        if taps.count >= 3 {
            taps = []
            tapLineTurn += 1
            speech = AssistantChatter.dizzy(tapLineTurn, look: coordinator.tenWardrobe.look)
            lastLine = now
            return
        }
        tapCount += 1
        guard tapCount.isMultiple(of: 2), now.timeIntervalSince(lastLine) >= AssistantChatter.tapLineGap else { return }
        tapLineTurn += 1
        let wardrobe = coordinator.tenWardrobe
        let lines = AssistantChatter.tapLines(look: wardrobe.look, wearing: wardrobe.outfit())
        say(AssistantChatter.line(tapLineTurn, of: lines), turn: tapLineTurn)
    }

    /// The chat open last, then the other latest chats.
    private var chats: [AgentThreadSummary] {
        let current = model.currentThread
        return [current].compactMap { $0 } + model.recentThreads.filter { $0.id != current?.id }
    }

    /// The latest chats; a tap opens one, a long press deletes it. A `FormSection` (DesignKit
    /// 8.6.0): the header 12 pt above the card, each chat a row that pads itself 12 pt, the
    /// section's divider under each row's text.
    private var recentChats: some View {
        // No header: the page's title says what these are.
        FormSection {
            ForEach(chats) { thread in
                Button {
                    Task {
                        if await model.open(threadId: thread.id) { showChat() }
                    }
                } label: {
                    ItemRow(
                        thread.title,
                        meta: [MetaLine([.text(Formatting.relativeTime(thread.updatedAt))])],
                        leading: .symbol("bubble.left.and.text.bubble.right"),
                        style: .large,
                        titleLineLimit: 1
                    ) {
                        DisclosureChevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // The button keeps the row's divider inset to itself, past the symbol.
                .rowDividerInset(ItemRowStyle.large.symbolDividerInset)
                .contextMenu {
                    Button(role: .destructive) {
                        Task { await model.deleteThread(thread.id) }
                    } label: {
                        Label(String(localized: "assistant.recent.delete"), symbol: "trash")
                    }
                }
            }
        }
        .animation(AppAnimation.smooth, value: chats.map(\.id))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Behaviour

    /// The open chat as the only page over the home.
    private func showChat() {
        var chat = NavigationPath()
        chat.append(AssistantPage.chat)
        path = chat
    }

    /// Opens the feedback talk (AssistantViewModel.startFeedback). Its message leaves Home once
    /// the answer is sent; someone who likes Tenra and has just said so is then asked for a
    /// rating by Apple's prompt.
    private func startFeedback(_ notice: AssistantNotice) {
        guard let transport = coordinator.feedbackTransport else { return }
        let source: AgentFeedbackMessage.Source = FeedbackAsk.isTrialNotice(notice.id) ? .trial : .notice
        let started = model.startFeedback(source: source, transport: transport) { mood in
            AssistantInbox.shared.markRead(notice.id)
            if mood == .good {
                // Once Ten's thanks have been read, not over them.
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    RatingPromptService.shared.requestNativeReview()
                }
            }
        }
        if started {
            topicQuestions = []
            draft = ""
            // The talk ends in Apple's rating prompt for someone who likes Tenra: the rating ask
            // must not come up over it while the person is typing, nor again on this version.
            RatingPromptService.shared.markPromptedThisVersion()
        }
        showChat()
    }

    /// The one-tap action of a message Ten wrote: the phone drafts it and the draft's card opens
    /// in a new chat. The message counts as read. Nothing happens when what it was about is gone
    /// or a reply is still coming (its chat is shown instead).
    private func act(on notice: AssistantNotice) async {
        guard !model.isBusy else {
            showChat()
            return
        }
        await coordinator.debtStore.load()
        guard let action = AssistantNoticeAction(
            notice: notice,
            series: coordinator.transactionStore.recurringSeries,
            debts: coordinator.debtStore.debts,
            now: Date()
        ), model.startDraft(action.operations, saying: action.title) else { return }
        AssistantInbox.shared.markRead(notice.id)
        topicQuestions = []
        draft = ""
        showChat()
    }

    /// Starts a new chat with a question or a message Ten wrote. A plain record is drafted on
    /// the phone and needs no consent (FastPath); anything else waits for the cloud mode. While
    /// a chat is still answering or drafting a record, it is shown instead (the text stays).
    private func start(_ start: Start) {
        guard !model.isBusy else {
            showChat()
            return
        }
        switch start {
        case .question(let raw, let spoken):
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            model.reset()
            topicQuestions = []
            if hasConsent {
                draft = ""
                showChat()
                Task { await model.send(text, spoken: spoken, cloudAllowed: true) }
            } else {
                Task {
                    if await model.send(text, spoken: spoken, cloudAllowed: false) {
                        draft = ""
                        showChat()
                    } else {
                        awaitingConsent = start
                        showingConsent = true
                    }
                }
            }
        case .notice(let notice):
            // "How do you like Tenra?": a talk scripted on the phone whose answer goes to the
            // owner, not the model, so it waits for no consent.
            if notice.kind == .feedback {
                startFeedback(notice)
                return
            }
            guard hasConsent else {
                awaitingConsent = start
                showingConsent = true
                return
            }
            model.reset()
            AssistantInbox.shared.markRead(notice.id)
            showChat()
            Task { await model.ask(about: notice) }
        }
    }

    /// The screenshot capture's questions, tapped in order (ScreenshotDemoTransport).
    private var presets: [String] {
        #if DEBUG
        if ScreenshotDemoMode.isActive { return ScreenshotDemoReply.current().questions }
        #endif
        return []
    }

    /// Questions about the person's money and plans ("Ask").
    private static var moneyQuestions: [String] {
        [
            String(localized: "assistant.preset.month"),
            String(localized: "assistant.preset.allowance"),
            String(localized: "assistant.preset.compare"),
            String(localized: "assistant.preset.budgets"),
            String(localized: "assistant.preset.subscriptions"),
            String(localized: "assistant.preset.save"),
            String(localized: "assistant.preset.invest"),
        ]
    }

    /// How to do things in Tenra ("How to"), starting with what this person has not set up yet
    /// (at most two, AssistantSetupQuestions).
    private var howToQuestions: [String] {
        let setup = AssistantSetupQuestions.questions(
            capturing: WalletCaptureStore.shared.hasEverCaptured,
            budgets: coordinator.transactionStore.categories.filter { ($0.budgetAmount ?? 0) > 0 }.count,
            iCloudBackups: coordinator.cloudSyncViewModel.iCloudEnabled
        )
        let howTo = AssistantTopic.app.questions.filter { !setup.contains($0) }
        return Array((setup + howTo).prefix(4))
    }
}

enum AssistantMetrics {
    /// The greeting's mascot: Ten is the screen.
    static let heroMascot: CGFloat = 220
    /// The room over the greeting's mascot for its words (DesignKit 4.10): a line of two rises
    /// about this far over Ten's square.
    static let speechRoom: CGFloat = 48
    /// How long the home waits before Ten greets.
    static let greetingDelay: Duration = .seconds(0.8)
    /// The coin for money put aside, once the greeting has been read.
    static let coinAfterGreeting: Duration = .seconds(4)
    /// Seconds left alone on the home before Ten dozes off (a tap wakes it).
    static let dozesAfter: Double = 45
    /// Words beside Ten in a chat: from the middle of the navigation bar to the screen's edge.
    static let chatSpeechWidth: CGFloat = 150
    /// Ten's glass circle in the middle of a chat's navigation bar (the owner's references).
    static let chatBadgeCircle: CGFloat = 64
    /// Ten inside the circle.
    static let chatBadgeCreature: CGFloat = 52
    /// How far the status capsule rides over the circle's bottom edge.
    static let chatBadgeLabelOverlap: CGFloat = 12
    /// How far the badge rises into the navigation bar: the circle's middle on the bar's.
    static let chatBadgeLift: CGFloat = 54
    /// The longest question: plenty for a person, short enough to keep the turn cheap.
    static let questionLimit = 1000
    /// The free answers left from which the composer shows the count.
    static let allowanceHint = 3
    /// The person agreed to the cloud mode (the consent sheet's "Turn on").
    static let consentKey = "assistant.cloudConsent.v1"

    /// The tools after which Ten, still working, looks determined rather than thoughtful.
    static let determinedAfterTools = 3

    /// What Ten shows: thinking while the assistant runs tools (determined after a long run),
    /// answering while it writes the reply, the reply's mood after, confused or sad when a
    /// question was not answered. While an attachment is read (`reading`, 0...1) it fills with
    /// light; a reply with a total shows the currency's sign; at rest late at night, sleepy.
    static func mood(for model: AssistantViewModel, reading: Double? = nil, at date: Date = .now) -> ParticleCreature.Mood {
        switch model.phase {
        case .working:
            guard model.streamingReply.isEmpty else { return .answering }
            return model.toolsRun >= determinedAfterTools ? .determined : .thinking
        case .failed(let failure):
            return failure == .offline ? .sad : .confused
        case .idle:
            if let reading { return .working(progress: reading) }
            switch model.replyMood {
            case .happy: return .happy
            case .concerned: return .worried
            case .sad: return .sad
            case .celebrate: return .celebrating
            case .proud: return .proud
            case .surprised: return .surprised
            case .love: return .love
            case .playful: return .wink
            case .empty: return .idle
            case .idle:
                // The coin holds one character ("₸", "$"), not "R$" or "CHF".
                if let currency = model.replyTotalCurrency {
                    let symbol = Formatting.currencySymbol(for: currency)
                    if symbol.count == 1 { return .glyph(symbol) }
                }
                return AssistantChatter.isLate(date) ? .sleepy : .idle
            }
        }
    }
}
