//
//  SubscriptionReminderCancelTests.swift
//  TenraTests
//
//  A stopped series' reminders are removed by their ids, without asking iOS which are pending:
//  every reminder the form offers has to be among them, and no other series'.
//

import Testing
@testable import Tenra

@MainActor
struct SubscriptionReminderCancelTests {

    @Test func theIdsCoverEveryReminderTheFormOffers() {
        let ids = Set(SubscriptionNotificationScheduler.shared.notificationIds(for: "gym"))
        let offered = ReminderOption.menuOptions.flatMap { Array($0.value.asOffsets) }

        #expect(!offered.isEmpty)
        for offset in offered {
            #expect(ids.contains("subscription_gym_\(offset)"))
        }
        #expect(ids.allSatisfy { $0.hasPrefix("subscription_gym_") })
    }
}
