//
//  HealthScoreHeroCard.swift
//  Tenra
//
//  Large hero card on the Financial Health detail screen:
//  half-circle score gauge (0–100, zone ticks at 40/70, colour-matched glow)
//  + score + grade capsule + grade-band subtitle. 2026-07 visual refresh:
//  the full progress ring became a HeroHalfGauge — the score has a fixed
//  0–100 scale with meaningful zone boundaries, which is gauge semantics.
//  Adapter over DesignKit's `ScoreGaugeCard`: maps the score, its grade colour
//  and the grade-band copy. The score decodes itself on appearance (`decodesScore`).
//  DesignKit 4.2.0: the `.hero` style, the top of the screen edge to edge (no
//  `.screenPadding()`): a gauge wider than the screen with a knob, "84/100", on a
//  gradient of the grade colour that reaches under the navigation bar.
//  DesignKit 4.3.0: a trend capsule with the change in points against the score at the end
//  of last month ("↗ +5 since last month"), when there is one.
//

import SwiftUI

struct HealthScoreHeroCard: View {
    let score: FinancialHealthScore
    /// True when the score is meaningful (totalIncomeWindow > 0). When false,
    /// the ring and number are replaced with an "—" placeholder.
    let isAvailable: Bool

    private var gradeBandSubtitleKey: String {
        switch score.score {
        case 80...100: return "insights.health.subtitle.excellent"
        case 60..<80:  return "insights.health.subtitle.good"
        case 40..<60:  return "insights.health.subtitle.fair"
        default:       return "insights.health.subtitle.needsAttention"
        }
    }

    var body: some View {
        ScoreGaugeCard(
            score: isAvailable ? score.score : nil,
            maxScore: 100,
            zoneTicks: [40, 70],
            grade: score.grade,
            color: score.gradeColor,
            subtitle: String(localized: isAvailable
                             ? String.LocalizationValue(gradeBandSubtitleKey)
                             : "insights.health.unavailable.title"),
            // The score decodes itself as the screen opens.
            decodesScore: true,
            style: .hero,
            showsMaximum: true,
            trend: trend
        )
    }

    /// The change in points since the end of last month; none without an earlier score.
    private var trend: ScoreGaugeCard.Trend? {
        guard isAvailable, let previous = score.previousScore else { return nil }
        let change = score.score - previous
        return ScoreGaugeCard.Trend(
            direction: change > 0 ? .up : (change < 0 ? .down : .flat),
            change: Self.pointsText(change),
            caption: String(localized: "insights.health.trend.sinceLastMonth")
        )
    }

    /// "+5", "−3" (a minus sign, not a hyphen), "0".
    static func pointsText(_ change: Int) -> String {
        let magnitude = NumberDisplay.integer(abs(change))
        return change > 0 ? "+" + magnitude : (change < 0 ? "\u{2212}" + magnitude : magnitude)
    }
}

// MARK: - Previews

#Preview("Good score") {
    HealthScoreHeroCard(score: FinancialHealthScore.mockGood(), isAvailable: true)
}

#Preview("Needs attention") {
    HealthScoreHeroCard(score: FinancialHealthScore.mockNeedsAttention(), isAvailable: true)
}

#Preview("Unavailable") {
    HealthScoreHeroCard(score: .unavailable(), isAvailable: false)
        .screenPadding()
        .padding(.vertical, AppSpacing.md)
}
