//
//  WhatIfForecastTests.swift
//  TenraTests
//
//  "What if…" on the plan's example: 20 days to the salary, 260 400 ₸ on the accounts, rent of
//  150 000 ₸ and a payment of 2 400 ₸ ahead, 10 200 ₸ on a usual day; and the slider and Ten's
//  forecast_balance giving one number for one question.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
struct WhatIfForecastTests {

    private static let today = FastDateParser.date(from: "2026-12-16")!
    private static func day(_ text: String) -> Date { FastDateParser.date(from: text)! }

    private static let value = DailyAllowance.Value(
        amount: 5_400, currency: "KZT", income: day("2027-01-05"), setAside: 152_400,
        startBalance: 260_400, free: 108_000, days: 20,
        outflows: [
            .init(date: day("2027-01-01"), label: "Rent", amount: 150_000),
            .init(date: day("2026-12-20"), label: "Music", amount: 2_400),
        ],
        usualPerDay: 10_200, leftAtUsualPace: -96_000
    )

    @Test("What is left is the free money less the pace of each day, and what is tried on")
    func left() {
        var forecast = WhatIfForecast(value: Self.value, perDay: 10_200)
        #expect(forecast.left == -96_000)
        forecast.perDay = 4_000
        #expect(forecast.left == 28_000)
        forecast.changes = [.init(name: "Gifts", amount: -20_000, date: Self.day("2026-12-30"))]
        #expect(forecast.left == 8_000)
        forecast.changes.append(.init(name: "Bonus", amount: 50_000, date: Self.day("2026-12-25")))
        #expect(forecast.left == 58_000)
    }

    @Test("The line starts with today's balance, steps at each payment and ends with what is left")
    func line() {
        let forecast = WhatIfForecast(
            value: Self.value, perDay: 4_000, changes: [.init(name: "Gifts", amount: -20_000, date: Self.day("2026-12-30"))]
        )
        let line = forecast.line(from: Self.today, calendar: FastDateParser.calendar)
        #expect(line.first == .init(day: 0, balance: 260_400))
        #expect(line.last == .init(day: 20, balance: forecast.left))
        // Three steps: a day with one has two points.
        #expect(line.count == 21 + 3)
        #expect(line.filter { $0.day == 16 }.map(\.balance) == [174_000, 24_000])
        #expect(forecast.unchangedLine(from: Self.today, calendar: FastDateParser.calendar).last?.balance == -96_000)
    }

    @Test("The slider reaches past the usual day in round steps")
    func scale() {
        let scale = WhatIfForecast.scale(for: Self.value)
        #expect(scale.step == 200)
        #expect(scale.max == 22_000)
        // With savings the allowance is many times the usual day: the usual day still sets the scale.
        var rich = DailyAllowance.Value(amount: 163_483, currency: "KZT", income: nil, setAside: 0)
        rich.usualPerDay = 9_040
        #expect(WhatIfForecast.scale(for: rich).max == 20_000)
        #expect(WhatIfForecast.scale(for: rich).step == 200)
        #expect(WhatIfForecast.scale(for: rich, goal: 40_000).max >= 40_000)
        // Nothing to spend and no usual day yet: still a scale.
        let empty = WhatIfForecast.scale(for: DailyAllowance.Value(amount: 0, currency: "KZT", income: nil, setAside: 0))
        #expect(empty.max > 0 && empty.step > 0)
    }

    @Test("A goal runs until payday, in its own currency")
    func goal() throws {
        let goal = SpendingGoal(perDay: 8_000, currency: "KZT", until: "2027-01-05")
        #expect(goal.isActive(on: Self.today, currency: "KZT"))
        #expect(goal.isActive(on: Self.day("2027-01-04"), currency: "KZT"))
        #expect(!goal.isActive(on: Self.day("2027-01-05"), currency: "KZT"))
        #expect(!goal.isActive(on: Self.today, currency: "USD"))
        // Kept with the settings, and taken off with nil.
        let settings = AppSettings(baseCurrency: "KZT", payday: 5, spendingGoal: goal)
        let copy = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(copy.spendingGoal == goal)
        #expect(copy.payday == 5)
        copy.update(from: AppSettings(baseCurrency: "KZT"))
        #expect(copy.spendingGoal == nil)
    }
}
