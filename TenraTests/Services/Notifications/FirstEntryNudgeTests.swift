//
//  FirstEntryNudgeTests.swift
//  TenraTests
//
//  The one reminder for someone who left without recording anything (FirstEntryNudge): the
//  next day at the hour Tenra was used, kept within 10:00-20:00; scheduled once, never with
//  records, before onboarding is over or without a permission (the quiet one counts); removed
//  by a record; a tap lights the category grid again.
//

import Testing
import Foundation
import UserNotifications
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct FirstEntryNudgeTests {

    final class FakeCenter: SpendingReminderCenter {
        var status: UNAuthorizationStatus = .provisional
        var added: [UNNotificationRequest] = []
        var removed: [String] = []

        func pendingIdentifiers() async -> [String] { added.map(\.identifier) }
        func remove(_ identifiers: [String]) { removed += identifiers }
        func authorizationStatus() async -> UNAuthorizationStatus { status }
        func add(_ request: UNNotificationRequest) async { added.append(request) }
    }

    private let center = FakeCenter()
    private let defaults: UserDefaults
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }()

    init() {
        defaults = UserDefaults(suiteName: "FirstEntryNudgeTests.\(UUID().uuidString)")!
        // Each test puts its own fake in; it stays after the suite (no deinit: a suite instance
        // can be released off the main actor, and `assumeIsolated` there traps).
        FirstEntryNudge.center = center
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func parts(_ date: Date?) -> [Int] {
        guard let date else { return [] }
        let c = calendar.dateComponents([.day, .hour, .minute], from: date)
        return [c.day ?? 0, c.hour ?? 0, c.minute ?? 0]
    }

    @Test("The next day at the hour Tenra was used, kept within 10:00 and 20:00")
    func fireDateFollowsTheHour() {
        #expect(parts(FirstEntryNudge.fireDate(after: at(21, 14, 35), calendar: calendar)) == [22, 14, 35])
        #expect(parts(FirstEntryNudge.fireDate(after: at(21, 7, 10), calendar: calendar)) == [22, 10, 0])
        #expect(parts(FirstEntryNudge.fireDate(after: at(21, 23, 50), calendar: calendar)) == [22, 20, 0])
        #expect(parts(FirstEntryNudge.fireDate(after: at(31, 19, 59), calendar: calendar)).first == 1)
    }

    @Test("Only after onboarding, with nothing recorded, and once")
    func scheduleRule() {
        #expect(FirstEntryNudge.shouldSchedule(recordCount: 0, onboarded: true, alreadyScheduled: false))
        #expect(!FirstEntryNudge.shouldSchedule(recordCount: 1, onboarded: true, alreadyScheduled: false))
        #expect(!FirstEntryNudge.shouldSchedule(recordCount: 0, onboarded: false, alreadyScheduled: false))
        #expect(!FirstEntryNudge.shouldSchedule(recordCount: 0, onboarded: true, alreadyScheduled: true))
    }

    @Test("Scheduled once with the quiet permission; never twice")
    func schedulesOnce() async {
        await FirstEntryNudge.scheduleIfNeeded(recordCount: 0, onboarded: true, now: at(21, 14), defaults: defaults)
        await FirstEntryNudge.scheduleIfNeeded(recordCount: 0, onboarded: true, now: at(21, 18), defaults: defaults)
        #expect(center.added.map(\.identifier) == [FirstEntryNudge.identifier])
        #expect(defaults.bool(forKey: FirstEntryNudge.scheduledKey))
        let trigger = center.added.first?.trigger as? UNCalendarNotificationTrigger
        #expect(trigger?.dateComponents.day == 22)
        #expect(trigger?.repeats == false)
    }

    @Test("Without a permission nothing is scheduled, and it is tried again later")
    func waitsForPermission() async {
        center.status = .denied
        await FirstEntryNudge.scheduleIfNeeded(recordCount: 0, onboarded: true, now: at(21, 14), defaults: defaults)
        #expect(center.added.isEmpty)
        #expect(!defaults.bool(forKey: FirstEntryNudge.scheduledKey))
        center.status = .authorized
        await FirstEntryNudge.scheduleIfNeeded(recordCount: 0, onboarded: true, now: at(21, 15), defaults: defaults)
        #expect(center.added.count == 1)
    }

    @Test("Someone with records gets nothing; a record removes a scheduled one")
    func recordsStopIt() async {
        await FirstEntryNudge.scheduleIfNeeded(recordCount: 3, onboarded: true, now: at(21, 14), defaults: defaults)
        #expect(center.added.isEmpty)
        FirstEntryNudge.cancel()
        #expect(center.removed == [FirstEntryNudge.identifier])
    }

    @Test("A tap lights the category grid again")
    func tapResetsTheHint() {
        defaults.set(true, forKey: FeatureTourState.Hint.homeCategories.rawValue)
        FirstEntryNudge.noteTapped(defaults: defaults)
        #expect(!defaults.bool(forKey: FeatureTourState.Hint.homeCategories.rawValue))
    }

    @Test("Its tap counts as its own opener")
    func itsTapIsCounted() {
        #expect(UsageOpenVia.notification(identifier: FirstEntryNudge.identifier) == .firstEntryNudge)
    }
}
