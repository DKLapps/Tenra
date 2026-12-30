//
//  WhatIfForecast.swift
//  Tenra
//
//  "What if…" on Analytics (WhatIfView): the money until payday with another daily pace and with
//  purchases or income tried on. The figures are "Until payday"'s own (DailyAllowance.Value, Ten's
//  forecast_balance), so for the same question the slider and Ten give one number
//  (`left_at_this_pace`; pinned by WhatIfForecastTests).
//

import Foundation

struct WhatIfForecast {
    /// A purchase or an income tried on: nothing is recorded.
    struct Change: Identifiable, Equatable {
        var id = UUID()
        var name: String
        /// Below zero a purchase, above it income, in the base currency.
        var amount: Double
        var date: Date
    }

    /// The balance at the end of a day; two on one day are the step a payment makes.
    struct Point: Equatable {
        /// Days from today.
        let day: Int
        let balance: Double
    }

    let value: DailyAllowance.Value
    var perDay: Double
    var changes: [Change] = []

    /// What is left on the last day; below zero, what is missing.
    var left: Double {
        value.free + changes.reduce(0) { $0 + $1.amount } - perDay * Double(value.days)
    }

    /// The balance day by day, a step where a payment or a change falls.
    func line(from today: Date, calendar: Calendar = .current) -> [Point] {
        Self.line(
            start: value.startBalance, days: value.days, perDay: perDay,
            steps: value.outflows.map { ($0.date, -$0.amount) } + changes.map { ($0.date, $0.amount) },
            today: today, calendar: calendar
        )
    }

    /// "If nothing changes": the usual day and the payments; empty before there is a usual day.
    func unchangedLine(from today: Date, calendar: Calendar = .current) -> [Point] {
        guard let usual = value.usualPerDay else { return [] }
        return Self.line(
            start: value.startBalance, days: value.days, perDay: usual,
            steps: value.outflows.map { ($0.date, -$0.amount) }, today: today, calendar: calendar
        )
    }

    private static func line(
        start: Double, days: Int, perDay: Double, steps: [(date: Date, amount: Double)], today: Date, calendar: Calendar
    ) -> [Point] {
        let first = calendar.startOfDay(for: today)
        var stepOfDay: [Int: Double] = [:]
        for step in steps {
            let day = calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: step.date)).day ?? 0
            stepOfDay[min(max(0, day), days), default: 0] += step.amount
        }
        var balance = start
        var points: [Point] = []
        for day in 0...max(0, days) {
            if day > 0 { balance -= perDay }
            points.append(Point(day: day, balance: balance))
            if let step = stepOfDay[day] {
                balance += step
                points.append(Point(day: day, balance: balance))
            }
        }
        return points
    }

    /// The slider's end and step, in round figures (1, 2, 5): twice the usual day, or the goal that
    /// runs. The allowance only without a usual day: with savings it is many times the usual, and a
    /// real day would sit at the slider's very start.
    static func scale(for value: DailyAllowance.Value, goal: Double? = nil) -> (max: Double, step: Double) {
        let usual = value.usualPerDay ?? 0
        let reach = Swift.max((usual > 0 ? usual : value.amount) * 2, (goal ?? 0) * 1.25, 1)
        let step = nice(reach / 150)
        return ((reach / (step * 10)).rounded(.up) * step * 10, step)
    }

    private static func nice(_ value: Double) -> Double {
        let power = pow(10, floor(log10(value)))
        for factor in [1.0, 2, 5] where value <= factor * power { return factor * power }
        return 10 * power
    }
}

/// "Keep to 8 000 ₸ a day" until payday (AppSettings.spendingGoal): the figure "Until payday" and the
/// widget show large, until the day it runs to or until it is taken off.
nonisolated struct SpendingGoal: Codable, Equatable, Sendable {
    let perDay: Double
    let currency: String
    /// The first day it no longer covers (`yyyy-MM-dd`): the payday.
    let until: String

    func isActive(on date: Date, currency base: String) -> Bool {
        currency == base && FastDateParser.string(from: date) < until
    }
}
