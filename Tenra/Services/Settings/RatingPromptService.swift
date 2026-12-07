//
//  RatingPromptService.swift
//  Tenra
//
//  Decides WHEN to ask for an App Store rating, and asks: Apple's own prompt, no survey of ours
//  before it (the founder's decision of 2026-12-07, docs/backlog/2026-12-07-more-ratings.md).
//
//  • Only people who have used Tenra: `txThreshold` entries added through any path (form, voice,
//    receipt, statement or CSV import, Siri) and a later calendar day than the install's. Never on
//    a cold open or after an error.
//  • Checked at three kinds of moments: a save, a returning session (20 s in, never on open) and
//    a success moment (an insight or weekly digest opened, the year in review closed, Ten's
//    moment closed, a purchase on the paywall).
//  • The prompt is Apple's `AppStore.requestReview(in:)`, which Apple itself shows at most three
//    times in 365 days, whatever the app asks. We ask at most once per marketing version: iOS
//    lets a new version ask again, and an ask Apple chose not to show still counts.
//  • Asked only when nothing is presented over the app (most saves happen in a sheet, and the
//    prompt over a sheet would be lost), polling for a clear screen for up to two minutes.
//  • Ten's "How do you like Tenra?" no longer holds it back: someone who answers there that
//    they like Tenra gets Apple's prompt at the end of the talk (AssistantView), which uses up
//    this version's ask.
//  • Every ask is counted (`UsageCounter.rating(.asked)`), the Settings row's taps too.
//

import StoreKit
import UIKit
import os

@MainActor
final class RatingPromptService {

    static let shared = RatingPromptService()

    /// Tenra's "Write a Review" page in the App Store: Settings' "Rate Tenra" and Ten's reply
    /// to praise open it.
    nonisolated static let writeReviewURL = URL(string: "https://apps.apple.com/app/id6761530361?action=write-review")!

    // MARK: Thresholds (tunable)

    nonisolated static let txThreshold = 3

    /// Pure eligibility rule, pinned by `RatingPromptServiceTests`: enough entries, and today is
    /// a later calendar day than the install's (the person came back).
    nonisolated static func meetsThresholds(transactions: Int, installed: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard transactions >= txThreshold, let installed else { return false }
        return calendar.startOfDay(for: now) > calendar.startOfDay(for: installed)
    }

    // MARK: Storage

    private let defaults: UserDefaults
    private let log = Logger(subsystem: "Tenra", category: "RatingPrompt")
    private var presentationTask: Task<Void, Never>?

    private enum Key {
        static let installDate = "rating.installDate"
        static let txCount = "rating.txCount"
        static let lastPromptedVersion = "rating.lastPromptedVersion"
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The first day Tenra was opened on this phone, for rules counted from it (FeedbackAsk).
    nonisolated static func installDate(defaults: UserDefaults = .standard) -> Date? {
        defaults.object(forKey: "rating.installDate") as? Date
    }

    // MARK: Signals

    /// Call once when the app becomes active (cold launch or foreground). A returning
    /// user who is already eligible is asked after they've settled in, not on open.
    func recordSession() {
        if defaults.object(forKey: Key.installDate) == nil {
            defaults.set(Date(), forKey: Key.installDate)
        }
        scheduleIfEligible(after: .seconds(20))
    }

    /// Call after transactions are successfully saved by the user (form, voice, receipt,
    /// import, Siri). `count` > 1 for batch saves such as a statement import.
    /// `promptNow: false` only counts — for flows that stay busy after the save (the Voice
    /// tab re-arms the microphone); eligibility is then picked up on the next session.
    func recordTransactionAdded(count: Int = 1, promptNow: Bool = true) {
        guard count > 0 else { return }
        defaults.set(defaults.integer(forKey: Key.txCount) + count, forKey: Key.txCount)
        if promptNow {
            scheduleIfEligible(after: .seconds(1))
        }
    }

    /// Call at a positive moment that is not a save: an insight or weekly digest opened, the
    /// year in review closed, Ten's moment closed, a purchase on the paywall. `delay` lets
    /// whatever closes settle first.
    func recordSuccessMoment(after delay: Duration = .seconds(3)) {
        scheduleIfEligible(after: delay)
    }

    // MARK: Eligibility

    var isEligible: Bool {
        guard OnboardingState.isCompleted else { return false }
        // Already asked on this version: don't ask again.
        guard defaults.string(forKey: Key.lastPromptedVersion) != appVersion else { return false }
        return Self.meetsThresholds(
            transactions: defaults.integer(forKey: Key.txCount),
            installed: defaults.object(forKey: Key.installDate) as? Date,
            now: Date()
        )
    }

    // MARK: Presentation

    /// Waits `delay`, then asks for the rating once nothing is presented over the app. Most
    /// saves happen inside a sheet (add form, import, voice), and Apple's prompt over one would
    /// be lost, so poll for a clear screen (bounded).
    private func scheduleIfEligible(after delay: Duration) {
        guard presentationTask == nil, isEligible else { return }
        presentationTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            for _ in 0..<60 {
                guard let self, !Task.isCancelled else { return }
                guard self.isEligible else { self.presentationTask = nil; return }
                if Self.isScreenClear {
                    self.log.debug("Rating prompt eligible: asking Apple")
                    self.presentationTask = nil
                    self.requestNativeReview()
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
            self?.presentationTask = nil
        }
    }

    /// True when the app is in the foreground and its root has nothing presented on top.
    private static var isScreenClear: Bool {
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let root = scene.keyWindow?.rootViewController else { return false }
        return root.presentedViewController == nil && !AppLockService.shared.shouldShowOverlay
    }

    // MARK: Native prompt

    /// Asks Apple for its rating prompt and records the version so we don't ask again on it.
    /// Apple decides whether the prompt actually shows.
    func requestNativeReview() {
        markPromptedThisVersion()
        UsageEvents.shared.count(.rating(.asked))
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else {
            log.error("No active scene for review request")
            return
        }
        AppStore.requestReview(in: scene)
    }

    /// Records that this version has been handled, so we don't nag again on it.
    func markPromptedThisVersion() {
        defaults.set(appVersion, forKey: Key.lastPromptedVersion)
    }
}
