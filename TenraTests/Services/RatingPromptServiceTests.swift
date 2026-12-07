//
//  RatingPromptServiceTests.swift
//  TenraTests
//
//  Pins the rating ask's eligibility rule (2026-12-07): at least three entries, and a later
//  calendar day than the install's. Before it asked after five entries and a second session or
//  two days, behind a survey of its own, and three weeks of installs brought no new rating.
//

import Foundation
import Testing
@testable import Tenra

struct RatingPromptServiceTests {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Almaty")!
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func eligible(tx: Int, installed: Date?, now: Date) -> Bool {
        RatingPromptService.meetsThresholds(transactions: tx, installed: installed, now: now, calendar: calendar)
    }

    @Test func tooFewEntriesNeverEligible() {
        #expect(!eligible(tx: 2, installed: at(1, 12), now: at(20, 12)))
    }

    @Test func theInstallDayIsNeverEnough() {
        #expect(!eligible(tx: 30, installed: at(1, 0), now: at(1, 23)))
    }

    @Test func threeEntriesOnALaterDayAreEnough() {
        #expect(eligible(tx: 3, installed: at(1, 23), now: at(2, 0)))
        #expect(eligible(tx: 3, installed: at(1, 12), now: at(9, 12)))
    }

    @Test func noInstallDateIsNotEligible() {
        #expect(!eligible(tx: 10, installed: nil, now: at(9, 12)))
    }
}
