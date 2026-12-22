//
//  FeedbackAsk.swift
//  Tenra
//
//  When Ten asks what the person thinks of Tenra (docs/domains/assistant.md §6, "Feedback").
//  The owner has no other way to hear from people: the app has no accounts and no analytics.
//  Ten asks on Home, in "Ten writes"; the answer is a short talk in Ten's chat, scripted on the
//  phone (AssistantViewModel.startFeedback), whose words go to the server's
//  `POST /v1/feedback`, not to the model.
//
//  The rounds are counted from the install day, so nothing needs storing: round 1 opens on the
//  third day for someone with five entries, the next every 45 days while the person still
//  records. Each round's message has its own key, and the inbox never posts a key twice, so a
//  round asks once, answered or hidden.
//

import Foundation

nonisolated enum FeedbackAsk {
    /// Days from the install to the first ask.
    static let firstAfterDays = 3
    /// Days between asks.
    static let everyDays = 45
    /// Entries before the first ask: someone who has not used Tenra has nothing to say yet.
    static let firstAfterEntries = 5
    /// A later round asks only someone who recorded within this many days.
    static let activeWithinDays = 14

    /// The round open now, or nil: too early, too few entries, or a later round for someone
    /// who stopped recording.
    static func round(installed: Date?, entries: Int, lastRecorded: Date?, now: Date) -> Int? {
        guard let installed, entries >= firstAfterEntries else { return nil }
        let days = now.timeIntervalSince(installed) / 86_400
        guard days >= Double(firstAfterDays) else { return nil }
        let round = 1 + Int((days - Double(firstAfterDays)) / Double(everyDays))
        if round > 1 {
            guard let lastRecorded,
                  now.timeIntervalSince(lastRecorded) <= Double(activeWithinDays) * 86_400 else { return nil }
        }
        return round
    }

    /// The key of a round's message in Ten's inbox.
    static func noticeID(round: Int) -> String { "feedback:\(round)" }

    /// The key of Ten's question after Tenra Pro's renewal was turned off in a trial: one per
    /// trial (its end), so it asks once, answered or hidden.
    static func trialNoticeID(trialEnds: Date) -> String {
        "\(trialNoticePrefix)\(Int(trialEnds.timeIntervalSince1970))"
    }

    static let trialNoticePrefix = "feedback:trial:"

    static func isTrialNotice(_ id: String) -> Bool { id.hasPrefix(trialNoticePrefix) }
}

extension AssistantNotices {
    /// Ten's "what do you think of Tenra?" for the round open now. Its button opens the
    /// feedback talk in Ten's chat (AssistantViewModel.startFeedback), which spends no answer.
    static func feedbackAsk(round: Int?, now: Date) -> AssistantNotice? {
        guard let round else { return nil }
        return AssistantNotice(
            id: FeedbackAsk.noticeID(round: round),
            kind: .feedback,
            title: String(localized: "feedback.notice.title"),
            body: String(localized: "feedback.notice.body"),
            mood: .idle,
            question: "",
            insightId: nil,
            createdAt: now
        )
    }

    /// Tenra Pro's renewal is off while the trial runs (docs/promotion-plan.md §6, 2026-11-23:
    /// all five trials of November were turned off, four on the second day, and nobody knows
    /// why). Ten asks what did not suit; the button opens the talk with three reasons as chips
    /// (`AssistantViewModel.startFeedback(source: .trial)`), and the answer goes to the owner.
    /// Nil for anyone else: no Pro, renewal on, a payment that did not go through (nobody turned
    /// anything off, BillingIssueCard says what happened), a paid period, lifetime.
    static func trialRenewalOff(_ status: ProStatus?, now: Date) -> AssistantNotice? {
        guard let status, status.isTrial, !status.willRenew, !status.billingIssue,
              let trialEnds = status.expirationDate, trialEnds > now else { return nil }
        return AssistantNotice(
            id: FeedbackAsk.trialNoticeID(trialEnds: trialEnds),
            kind: .feedback,
            title: String(localized: "feedback.trial.notice.title"),
            body: String(localized: "feedback.trial.notice.body"),
            mood: .concerned,
            question: "",
            insightId: nil,
            createdAt: now
        )
    }
}
