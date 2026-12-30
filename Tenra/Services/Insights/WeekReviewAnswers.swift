//
//  WeekReviewAnswers.swift
//  Tenra
//
//  What the person answered in the week's review (WeekReview): which questions are done this week and
//  the places where a large purchase happens often. "One-off" itself is on the transaction. Kept on
//  the phone, cleared with the data.
//

import Foundation
import Observation

@Observable
@MainActor
final class WeekReviewAnswers {
    static let shared = WeekReviewAnswers()

    private struct State: Codable, Equatable {
        /// The week `answered` is about.
        var week = ""
        /// The transactions answered or skipped.
        var answered: Set<String> = []
        /// By `WeekReview.Question.key`: the amount "it happens often" was said about.
        var often: [String: Double] = [:]
    }

    private var state: State
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "analytics.weekReview"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        state = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    var often: [String: Double] { state.often }

    /// The questions left this week, at most four with those already answered.
    /// - Parameter shown: the categories and merchants of the cards above, which ask already.
    func remaining(of review: WeekReview?, besides shown: Set<String> = []) -> [WeekReview.Question] {
        guard let review else { return [] }
        let answered = review.week == state.week ? state.answered : []
        return Array(
            review.questions
                .filter { !answered.contains($0.id) && !shown.contains($0.categoryKey) && !shown.contains($0.merchant) }
                .prefix(max(0, WeekReview.limit - answered.count))
        )
    }

    func answer(_ question: WeekReview.Question, week: String, often isOften: Bool) {
        if state.week != week {
            state.week = week
            state.answered = []
        }
        state.answered.insert(question.id)
        if isOften { state.often[question.key] = question.amount }
        save()
    }

    /// The data was deleted or replaced by a backup.
    func clear() {
        state = State()
        defaults.removeObject(forKey: Self.key)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
