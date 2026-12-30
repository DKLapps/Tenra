//
//  HealthRaise.swift
//  Tenra
//
//  The advice beside the health score on Analytics (ReserveSection): "To raise the score: put aside
//  20% of your income, now 14%".
//

import Foundation

/// What would raise the health score most, in a few words: the part that loses it the most points.
nonisolated enum HealthRaise {
    enum Part: CaseIterable {
        case savings, budgets, recurring, cushion, cashFlow
    }

    /// The part whose gap to 100 weighs most; nil when nothing would add three points.
    static func part(of score: FinancialHealthScore) -> Part? {
        let budgets = score.isBudgetComponentActive
        // The weights of `computeHealthScore`.
        let gaps: [(part: Part, points: Double)] = [
            (.savings, Double(100 - score.savingsRateScore) * (budgets ? 0.30 : 0.40)),
            (.budgets, budgets ? Double(100 - score.budgetAdherenceScore) * 0.25 : 0),
            (.recurring, Double(100 - score.recurringRatioScore) * (budgets ? 0.20 : 0.267)),
            (.cushion, Double(100 - score.emergencyFundScore) * (budgets ? 0.15 : 0.20)),
            (.cashFlow, Double(100 - score.cashflowScore) * (budgets ? 0.10 : 0.133)),
        ]
        // No one lives without a single regular payment: a share under a third is no advice.
        let open = gaps.filter { $0.points >= 3 && !($0.part == .recurring && score.recurringPercentOfIncome < 33) }
        return open.max { $0.points < $1.points }?.part
    }

    static func text(for score: FinancialHealthScore) -> String? {
        guard let part = part(of: score) else { return nil }
        let advice: String
        switch part {
        case .savings:
            advice = String(
                format: String(localized: "analytics.health.savings"),
                NumberDisplay.percent(20), NumberDisplay.percent(max(0, score.savingsRatePercent))
            )
        case .budgets:
            advice = String(format: String(localized: "analytics.health.budgets"), score.budgetsOnTrack, score.budgetsTotal)
        case .recurring:
            advice = String(
                format: String(localized: "analytics.health.recurring"),
                NumberDisplay.percent(33), NumberDisplay.percent(score.recurringPercentOfIncome)
            )
        case .cushion:
            advice = String(localized: "analytics.health.cushion")
        case .cashFlow:
            advice = String(localized: "analytics.health.cashFlow")
        }
        return String(format: String(localized: "analytics.health.raise"), advice)
    }
}
