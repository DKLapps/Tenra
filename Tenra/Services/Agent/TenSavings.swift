//
//  TenSavings.swift
//  Tenra
//
//  Whether money was put towards a goal since Ten's home was last open: Ten then drops a coin into
//  the piggy bank beside it, or shows the coin and is glad where there is no piggy. No amount shows.
//  Only what is saved in the goal's own currency counts (GoalStore.exactlySaved): a balance in
//  another one moves with the rate every day.
//

import Foundation

nonisolated enum TenSavings {
    /// What each goal had when the home was last open, by the goal's id.
    static let storageKey = "ten.savings"

    /// Some goal has more than it had. A goal that was not there then says nothing.
    static func grew(from before: [String: Double], to now: [String: Double]) -> Bool {
        now.contains { id, saved in
            guard let had = before[id] else { return false }
            return saved - had > 0.005
        }
    }

    /// Notes what the goals have now; true when one of them grew since the last time.
    static func noteVisit(_ saved: [String: Double], defaults: UserDefaults = .standard) -> Bool {
        let before = defaults.dictionary(forKey: storageKey) as? [String: Double] ?? [:]
        guard saved != before else { return false }
        defaults.set(saved, forKey: storageKey)
        return grew(from: before, to: saved)
    }
}
