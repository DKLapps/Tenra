//
//  AssistantChatView.swift
//  Tenra
//
//  One chat with the assistant, pushed from its home (AssistantView) as a page of its own
//  (docs/domains/assistant.md §4, §9): the person's questions in bubbles on the right, Ten's
//  replies in grey bubbles on the left with the app's own cards under them, the steps of the
//  turn as they happen (DesignKit's ActionLog), and the field with Ten's suggestions for what to
//  ask next in one row over it, where the thumb is. The navigation bar holds the way back to the
//  home and Ten in the middle: in a glass circle, with a glass capsule over its bottom edge that
//  says "Тэн" at rest and the step it is on while it works (the owner's references and
//  mockups, 2026-12-11). The badge hangs a little below the bar in a bar of its own
//  (safeAreaBar); the thread scrolls under it behind the system's soft scroll edge effect (no line under
//  the bar: the owner's call, 2026-12-11). The
//  tab bar steps aside (TabBarVisibility), so the chat has the screen.
//
//  Ten shows what is going on: thinking while it runs tools, answering while it writes, the
//  reply's mood after, confused or sad when a question could not be answered; its gestures
//  play their haptics (DesignKit 5.3.0). Until the first step or word, three dots wait under
//  the question (TypingIndicator); each step the assistant runs rises into the log and folds
//  into one line when the reply comes. The reply's text streams into its bubble as the model
//  writes it (AssistantStreamingReply) and can be selected and copied. A question sent here
//  enters as a message does (`.messageBubble`); the history the chat opened with does not move.
//
//  Sending a question scrolls it to the top of the screen, and its turn is at least a screen
//  tall, so a long reply is read from its start. A tap on the thread puts the keyboard away.
//  A thread that is not all from today (a chat kept from another day, picked up again) puts a
//  day line over the first question of each day (DesignKit's `ConversationDivider`, 8.9.0).
//
//  Without Pro, a line over the field counts the free answers once 3 or fewer are left
//  (docs/domains/assistant.md §11) and opens the paywall; a question over the allowance waits in
//  the thread with the Pro button and goes once Pro is on. The paperclip attaches a receipt or
//  a statement to this chat, the microphone dictates the next message.
//

import SwiftUI

struct AssistantChatView: View {
    @Bindable var model: AssistantViewModel
    /// What Ten wears; a celebrated reply puts the crown on.
    let wardrobe: TenWardrobeStore
    /// Where "Не то" sends a report (AgentReplyReport); nil hides the button (no server, no App
    /// Attest, the screenshot demo).
    var reportTransport: AgentFeedbackTransport? = nil

    @Environment(PremiumManager.self) private var premium
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(TimeFilterManager.self) private var timeFilterManager
    /// Optional so a preview without the tab bar's owner does not trap.
    @Environment(TabBarVisibility.self) private var tabBarVisibility: TabBarVisibility?
    @State private var showingVoice = false
    /// The answer whose "Не то" sheet is open.
    @State private var reporting: ReportedReply?
    @State private var attachmentSource: AssistantAttachmentSource?
    @State private var readingAttachment = false
    /// How far a statement being read has got (0...1), for Ten's light.
    @State private var readingProgress: Double?
    @State private var attachmentError: String?
    @State private var showingPaywall = false
    @State private var showingConsent = false
    @State private var showingEntryForm = false
    @State private var questionAwaitingConsent: String?
    @AppStorage(AssistantMetrics.consentKey) private var hasConsent = false
    @FocusState private var composerFocused: Bool
    @State private var scrollPosition = ScrollPosition(idType: UUID.self)
    /// The thread's visible height, which the latest turn fills at least.
    @State private var viewportHeight: CGFloat = 0
    // Ten's reactions.
    @State private var gesture: CreatureGesture = .nod
    @State private var gestureCount = 0
    /// The steps of the latest turn, for its log, and the question they belong to.
    @State private var steps: [ActionLog.Step] = []
    @State private var stepsTurn: UUID?
    /// What each logged step says once done, by its id.
    @State private var doneTitles: [String: String] = [:]
    /// The entries on screen when the chat opened: they do not enter as new messages.
    @State private var openedWith: Set<UUID> = []
    // Ten's offer of the evening reminder, under the turn once something was recorded while this
    // chat was open (SpendingReminder, docs/plan-spending-reminder.md §3.5).
    @AppStorage(SpendingReminder.lastRecordedKey) private var lastRecordedAt: Double = 0
    @AppStorage(SpendingReminder.offerKey) private var reminderOffer = SpendingReminder.OfferState.notAsked.rawValue
    @AppStorage(SpendingReminder.enabledKey) private var reminderOn = false
    @State private var openedAt = Date().timeIntervalSince1970

    var body: some View {
        thread
            .onChange(of: model.phase) { old, new in
                logStep(from: old, to: new)
                react(from: old, to: new)
            }
            .navigationBarTitleDisplayMode(.inline)
            // The chat has the screen: the tab bar steps aside while it is open (the stable owner
            // restores it, as for TransactionAddModal).
            .toolbar(.hidden, for: .tabBar)
            .onAppear {
                tabBarVisibility?.isHidden = true
                openedWith = Set(model.entries.map(\.id))
                model.refreshAllowance()
            }
            .onDisappear { tabBarVisibility?.isHidden = false }
            .onChange(of: premium.isPro) { model.refreshAllowance() }
            .paywallSheet(isPresented: $showingPaywall, source: .assistant, onUnlocked: {
                model.refreshAllowance()
                retryFailed()
            })
            .navigationDestination(isPresented: $showingEntryForm) { entryForm }
            .sheet(isPresented: $showingVoice) {
                AssistantVoiceSheet { send($0, spoken: true) }
            }
            .sheet(item: $reporting) { target in
                if let transport = reportTransport {
                    AssistantReplyReportSheet(exchange: target.exchange, transport: transport) {
                        model.markReported(target.id)
                    }
                }
            }
            .assistantConsent(
                isPresented: $showingConsent,
                onAllow: {
                    if let question = questionAwaitingConsent {
                        questionAwaitingConsent = nil
                        send(question)
                    }
                },
                onDecline: { questionAwaitingConsent = nil }
            )
    }

    /// The questions and replies, with the field floating at the bottom. At rest the thread
    /// starts under Ten; scrolled, it passes beneath. A thread that is not all from today says
    /// which day each question was asked (DesignKit's `ConversationDivider`).
    private var thread: some View {
        let days = AssistantViewModel.dayStarts(in: model.entries, now: .now)
        return ScrollView {
            // A plain stack: a lazy one guessed the heights of replies it had not drawn, and
            // a long reply scrolled the thread into empty space.
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                ForEach(earlierEntries) { entry in
                    entryRow(entry, day: days[entry.id])
                        .id(entry.id)
                }
                // The latest question and everything after it, at least a screen tall: sending
                // a question scrolls it to the top, and the reply is read from its start.
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    ForEach(currentTurn) { entry in
                        entryRow(entry, day: days[entry.id])
                            .id(entry.id)
                        if entry.id == stepsTurn, !steps.isEmpty {
                            ActionLog(steps, title: String(localized: "assistant.steps.title"))
                                .transition(.opacity)
                        }
                    }
                    turnFooter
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
                        .transition(.opacity)
                    }
                }
                .frame(minHeight: currentTurn.isEmpty ? 0 : viewportHeight, alignment: .top)
            }
            .screenPadding()
            // No top padding: Ten's bar already ends a little below it.
            .padding(.bottom, AppSpacing.lg)
            .animation(AppAnimation.smooth, value: model.entries.count)
            .animation(AppAnimation.smooth, value: model.isWorking)
            .animation(AppAnimation.smooth, value: readingAttachment)
            .animation(AppAnimation.smooth, value: steps)
        }
        .scrollPosition($scrollPosition)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
        } action: { _, height in
            viewportHeight = max(0, height - AppSpacing.lg)
        }
        .onChange(of: model.entries.last?.id) { _, _ in
            scrollToCurrentTurn()
        }
        .scrollDismissesKeyboard(.interactively)
        // A tap anywhere on the thread puts the keyboard away (buttons still work).
        .simultaneousGesture(TapGesture().onEnded { composerFocused = false })
        // Under the navigation bar and Ten the soft edge, named (built with Xcode 27 the
        // default is hard): the thread fades under the bar with no line (owner, 2026-12-11).
        .scrollEdgeEffectStyle(.soft, for: .top)
        // Under the composer the soft edge too.
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .safeAreaBar(edge: .top) { mascotBadge }
        .safeAreaBar(edge: .bottom) {
            AssistantComposerBar(
                model: model,
                draft: $model.draft,
                focus: $composerFocused,
                readingAttachment: readingAttachment,
                attachmentError: attachmentError,
                onAttach: { source in
                    attachmentError = nil
                    attachmentSource = source
                },
                onVoice: { showingVoice = true },
                onPaywall: { showingPaywall = true },
                onSend: { send(model.draft) },
                suggestions: model.suggestions,
                onSuggestion: { send($0) }
            )
        }
        .assistantAttachmentSources(
            source: $attachmentSource,
            reading: $readingAttachment,
            progress: $readingProgress,
            takesHandedOverFiles: false,
            onRead: { attachment, summary in
                HapticManager.success()
                model.attach(attachment, summary: summary)
            },
            onFailure: { message in
                HapticManager.error()
                attachmentError = message
            }
        )
    }

    // MARK: - Thread

    /// Ten in a glass circle in the middle of the navigation bar, a glass capsule over the
    /// circle's bottom edge with its name or the step it is on; the badge hangs a little below
    /// the bar in a bar of its own, so the thread's soft edge effect covers it. Touches go
    /// through to the thread.
    private var mascotBadge: some View {
        VStack(spacing: -AssistantMetrics.chatBadgeLabelOverlap) {
            ParticleCreature(mood: mascotMood, style: .compact, accessories: wardrobe.outfit())
                .creatureGesture(gesture, trigger: gestureCount, haptic: true)
                // It looks round and stretches between replies (DesignKit 4.11).
                .creatureAmbience(.lively)
                .frame(width: AssistantMetrics.chatBadgeCreature, height: AssistantMetrics.chatBadgeCreature)
                .frame(width: AssistantMetrics.chatBadgeCircle, height: AssistantMetrics.chatBadgeCircle)
                .glassEffect(.regular, in: Circle())
            Text(statusLabel)
                .font(AppTypography.caption.weight(.semibold))
                .foregroundStyle(AppColors.Text.primary)
                .lineLimit(1)
                .contentTransition(.opacity)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.xs)
                .glassEffect(.regular, in: Capsule())
                .animation(AppAnimation.smooth, value: statusLabel)
        }
        .padding(.top, -AssistantMetrics.chatBadgeLift)
        .padding(.bottom, AppSpacing.sm)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(statusLabel)
    }

    /// "Тэн" at rest, the step while it works, reading while an attachment is read.
    private var statusLabel: String {
        if readingAttachment { return String(localized: "assistant.attachment.reading") }
        if case .working(let step) = model.phase { return step.title }
        return String(localized: "assistant.name")
    }

    /// Where the latest turn starts: the last question or attachment.
    private var currentTurnStart: Int {
        model.entries.lastIndex { entry in
            switch entry.content {
            case .question, .attachment: true
            case .reply: false
            }
        } ?? model.entries.count
    }

    private var earlierEntries: ArraySlice<AssistantViewModel.Entry> {
        model.entries[..<currentTurnStart]
    }

    private var currentTurn: ArraySlice<AssistantViewModel.Entry> {
        model.entries[currentTurnStart...]
    }

    /// A record saved since this chat opened (a draft from Ten, say) and the offer unanswered.
    /// Where the person has just recorded something in this chat.
    private var showsReminderOffer: Bool {
        SpendingReminder.shouldOffer(hasRecords: lastRecordedAt > openedAt, offer: reminderOffer, enabled: reminderOn)
    }

    /// Under the latest turn: what the assistant is doing or writing, the Pro offer. The next
    /// questions sit over the field (AssistantComposerBar).
    @ViewBuilder
    private var turnFooter: some View {
        if model.isWorking, !model.streamingReply.isEmpty {
            AssistantStreamingReply(texts: model.streamingReply)
        } else if case .working = model.phase, !steps.contains(where: { $0.status == .running }) {
            // Until a step runs or the reply's first word: three dots.
            TypingIndicator()
                .transition(.popIn)
        } else if readingAttachment {
            workingRow(String(localized: "assistant.attachment.reading"))
                .transition(.opacity)
        }
        // Ten forgot something this chat mentions: it goes no further to the model.
        if model.isSealed, model.phase == .idle {
            Text(String(localized: "assistant.thread.sealed"))
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.tertiary)
        }
        if case .failed(let failure) = model.phase,
           failure == .proRequired || failure == .limitReached || failure == .freeLimit, !premium.isPro {
            DSButton(String(localized: "settings.pro.cta.title"), systemImage: "sparkles") {
                showingPaywall = true
            }
        }
        // The cloud does not answer in this country and the phone could not read the message as
        // a record: the way to add it by hand, so the refusal is not a dead end.
        if case .failed(let failure) = model.phase, failure.offersEntryForm {
            DSButton(String(localized: "assistant.region.addExpense"), systemImage: "plus") {
                showingEntryForm = true
            }
            .accessibilityIdentifier("assistant.region.addExpense")
        }
    }

    /// The category grid and its add form, pushed into the chat's stack as on an account's page.
    private var entryForm: some View {
        TransactionCategoryPickerView(
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            transactionStore: coordinator.transactionStore,
            timeFilterManager: timeFilterManager
        )
        .environment(timeFilterManager)
        .navigationTitle(String(localized: "assistant.region.addExpense"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The latest question at the top of the screen.
    private func scrollToCurrentTurn() {
        guard let first = currentTurn.first else { return }
        withAnimation(AppAnimation.smooth) {
            scrollPosition.scrollTo(id: first.id, anchor: .top)
        }
    }

    /// Retry sends the question to the cloud again: not once the person turned that off in
    /// Settings after it failed.
    private func retryFailed() {
        guard hasConsent else {
            showingConsent = true
            return
        }
        Task { await model.retry() }
    }

    /// An entry, under the day line when it starts a day: one row, so scrolling to it shows the day.
    @ViewBuilder
    private func entryRow(_ entry: AssistantViewModel.Entry, day: Date?) -> some View {
        if let day {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                ConversationDivider(date: day)
                entryView(entry)
            }
        } else {
            entryView(entry)
        }
    }

    @ViewBuilder
    private func entryView(_ entry: AssistantViewModel.Entry) -> some View {
        switch entry.content {
        case .question(let text):
            let failure: AssistantFailure? = if case .failed(let reason) = model.phase, model.failedEntry == entry.id { reason } else { nil }
            MessageBubble(
                text,
                failure: failure?.message,
                onRetry: failure?.canRetry == true ? { retryFailed() } : nil
            )
            // The whole question: with a failure of three lines under it, its text was cut to one line.
            .fixedSize(horizontal: false, vertical: true)
            .transition(openedWith.contains(entry.id) ? .identity : AnyTransition(MessageBubbleTransition(.outgoing)))
        case .reply(let reply, let results):
            AssistantReplyView(reply: reply, results: results, drafts: model.drafts)
            reportButton(for: entry.id)
        case .attachment(let summary):
            AssistantAttachmentCard(model: model, entryId: entry.id, summary: summary)
        }
    }

    /// "Не то" under the latest answer, and "Sent to the developer" under one reported.
    @ViewBuilder
    private func reportButton(for entryId: UUID) -> some View {
        if reportTransport != nil {
            if model.reportedReplies.contains(entryId) {
                DSButton(
                    String(localized: "assistant.report.done"),
                    systemImage: "checkmark",
                    appearance: .flat,
                    role: .neutral,
                    size: .small,
                    isDisabled: true
                ) {}
            } else if model.reportableReply == entryId, let exchange = model.reportExchange(for: entryId) {
                DSButton(
                    String(localized: "assistant.report.button"),
                    systemImage: "hand.thumbsdown",
                    appearance: .flat,
                    role: .neutral,
                    size: .small
                ) {
                    HapticManager.light()
                    reporting = ReportedReply(id: entryId, exchange: exchange)
                }
                .transition(.opacity)
            }
        }
    }

    /// The step the assistant is on; Ten over the thread thinks meanwhile.
    private func workingRow(_ title: String) -> some View {
        Text(title)
            .font(AppTypography.bodySmall)
            .foregroundStyle(AppColors.Text.secondary)
            .thinkingShimmer(isActive: true)
            .contentTransition(.opacity)
            .animation(AppAnimation.smooth, value: title)
    }

    // MARK: - Behaviour

    /// Sends the next message. A plain record is drafted on the phone and needs no consent
    /// (FastPath); anything else waits for the cloud mode to be turned on.
    private func send(_ text: String, spoken: Bool = false) {
        // Busy (an answer, or a record drafted on the phone): the text stays in the field.
        guard !model.isBusy, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if hasConsent { model.draft = "" }
        Task {
            if await model.send(text, spoken: spoken, cloudAllowed: hasConsent) {
                model.draft = ""
            } else if hasConsent {
                // Not taken after all: give the text back.
                if model.draft.isEmpty { model.draft = text }
            } else {
                questionAwaitingConsent = text
                showingConsent = true
            }
        }
    }

    private var mascotMood: ParticleCreature.Mood {
        AssistantMetrics.mood(for: model, reading: readingAttachment ? readingProgress ?? 0 : nil)
    }

    // MARK: - Ten's thoughts and reactions

    private func play(_ next: CreatureGesture) {
        gesture = next
        gestureCount += 1
    }

    /// Each step of the turn into its log: a new step rises in running, the one before it is
    /// done; when the work ends every step is done, or the last failed. A new question starts
    /// a new log.
    private func logStep(from old: AssistantViewModel.Phase, to new: AssistantViewModel.Phase) {
        let question = currentTurn.first?.id
        if stepsTurn != question {
            steps = []
            stepsTurn = question
        }
        func finishRunning(_ status: ActionLog.Step.Status) {
            for index in steps.indices where steps[index].status == .running {
                steps[index].status = status
                // Once done, the step says what was done.
                if status == .done, let done = doneTitles[steps[index].id] { steps[index].title = done }
            }
        }
        switch new {
        case .working(let step):
            guard let done = step.doneTitle else { return }
            // The same step again right after itself is one step; later it is a new one.
            if let last = steps.last, last.status == .running, last.id.hasSuffix("|\(step)") { return }
            let id = "\(steps.count)|\(step)"
            finishRunning(.done)
            doneTitles[id] = done
            steps.append(ActionLog.Step(id: id, step.title, systemImage: step.systemImage, status: .running))
        case .idle:
            finishRunning(.done)
        case .failed:
            finishRunning(.failed)
        }
    }

    /// When the work ends: a nod for a reply, a hop for a celebrated, proud or kind one, a
    /// shake when nothing was found, Ten's reaction to a question that was not answered.
    private func react(from old: AssistantViewModel.Phase, to new: AssistantViewModel.Phase) {
        guard case .working = old else { return }
        switch new {
        case .idle:
            switch model.replyMood {
            case .celebrate:
                play(.hop)
                // A crown for the rest of the day (AssistantWardrobe).
                wardrobe.celebrate()
            case .proud:
                play(.hop)
            case .love:
                play(.hop)
            case .concerned, .sad:
                play(.nod)
            case .surprised:
                play(.perk)
            case .empty:
                play(.shake)
            case .idle, .happy, .playful:
                play(.nod)
            }
        case .failed(let failure):
            play(AssistantChatter.reaction(to: failure).1)
        case .working:
            break
        }
    }
}

/// An answer and what "Не то" would send about it, as a sheet's item.
private struct ReportedReply: Identifiable {
    let id: UUID
    let exchange: AgentFeedbackMessage.Exchange
}
