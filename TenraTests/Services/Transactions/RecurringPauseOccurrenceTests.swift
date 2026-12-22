//
//  RecurringPauseOccurrenceTests.swift
//  TenraTests
//
//  M-5: pauseSubscription must prune future OCCURRENCES (not just future
//  transactions). Before the fix, pause deleted the future tx but left the
//  matching occurrence orphaned in RecurringStore, so resume could skip a
//  period or leave a gap (the generator's "should I generate?" guard sees an
//  occurrence that no longer has a backing transaction).
//

import Testing
import Foundation
@testable import Tenra

@MainActor
struct RecurringPauseOccurrenceTests {

    // MARK: - Harness

    private static func makeStore() -> TransactionStore {
        let repo = UserDefaultsRepository(
            userDefaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        )
        let recurring = RecurringStore(repository: repo)
        let balance = BalanceCoordinator(repository: repo)
        let store = TransactionStore(
            repository: repo,
            balanceCoordinator: balance,
            recurringStore: recurring
        )
        // validateSeries requires the category to exist by name and the account by id.
        store.categories = [
            CustomCategory(name: "Entertainment", iconSource: .sfSymbol("tv"),
                           colorHex: "#FF0000", type: .expense)
        ]
        store.accounts = [
            Account(id: "a1", name: "Main", currency: "USD", createdDate: Date(), balance: 0)
        ]
        store.rebuildAccountById()
        return store
    }

    private static func df() -> DateFormatter { DateFormatters.dateFormatter }

    /// Start date N months in the past so generateUpToNextFuture backfills past
    /// occurrences AND creates exactly one FUTURE occurrence.
    private static func startDate(monthsAgo: Int) -> String {
        let date = Calendar.current.date(byAdding: .month, value: -monthsAgo, to: Date())!
        return df().string(from: date)
    }

    private static func futureOccurrences(_ store: TransactionStore, seriesId: String) -> [RecurringOccurrence] {
        let today = Calendar.current.startOfDay(for: Date())
        return store.recurringOccurrences.filter { occ in
            guard occ.seriesId == seriesId else { return false }
            guard let date = Self.df().date(from: occ.occurrenceDate) else { return false }
            return date > today
        }
    }

    private static func futureTransactions(_ store: TransactionStore, seriesId: String) -> [Transaction] {
        let today = Calendar.current.startOfDay(for: Date())
        return store.transactions.filter { tx in
            guard tx.recurringSeriesId == seriesId else { return false }
            guard let date = Self.df().date(from: tx.date) else { return false }
            return date > today
        }
    }

    // MARK: - M-5

    @Test("pauseSubscription prunes the future occurrence, not just the future tx")
    func pausePrunesFutureOccurrence() async throws {
        let store = Self.makeStore()
        let series = RecurringSeries(
            id: "sub-1",
            isActive: true,
            amount: Decimal(10),
            currency: "USD",
            category: "Entertainment",
            description: "Netflix",
            accountId: "a1",
            frequency: .monthly,
            startDate: Self.startDate(monthsAgo: 2),
            kind: .subscription,
            status: .active
        )

        try await store.createSeries(series)

        // Sanity: creation generated a future occurrence + a future tx.
        #expect(!Self.futureOccurrences(store, seriesId: "sub-1").isEmpty,
                "createSeries should generate a future occurrence")
        #expect(!Self.futureTransactions(store, seriesId: "sub-1").isEmpty,
                "createSeries should generate a future tx")

        try await store.pauseSubscription(id: "sub-1")

        // After pause: no orphan future occurrence and no future tx.
        #expect(Self.futureTransactions(store, seriesId: "sub-1").isEmpty,
                "pause must delete future transactions")
        #expect(Self.futureOccurrences(store, seriesId: "sub-1").isEmpty,
                "pause must prune future occurrences (M-5)")
    }

    @Test("resume after pause regenerates exactly one correct future occurrence")
    func resumeAfterPauseRegeneratesNext() async throws {
        let store = Self.makeStore()
        let series = RecurringSeries(
            id: "sub-2",
            isActive: true,
            amount: Decimal(10),
            currency: "USD",
            category: "Entertainment",
            description: "Spotify",
            accountId: "a1",
            frequency: .monthly,
            startDate: Self.startDate(monthsAgo: 2),
            kind: .subscription,
            status: .active
        )

        try await store.createSeries(series)
        try await store.pauseSubscription(id: "sub-2")
        #expect(Self.futureOccurrences(store, seriesId: "sub-2").isEmpty)

        try await store.resumeSubscription(id: "sub-2")

        let futureOccs = Self.futureOccurrences(store, seriesId: "sub-2")
        #expect(futureOccs.count == 1,
                "resume should regenerate exactly one future occurrence, not skip/gap")

        // The regenerated occurrence must be a future date (the next period), and
        // there must be a matching future transaction for it.
        let futureTxs = Self.futureTransactions(store, seriesId: "sub-2")
        #expect(futureTxs.count == 1, "resume should create exactly one future tx")
    }

    // MARK: - Nothing is charged for a pause

    /// A subscription paused some months ago: its first charge, and nothing since.
    private static func pausedSeries(_ store: TransactionStore, id: String, pausedOn: String?) async throws {
        let start = startDate(monthsAgo: 4)
        try await store.createSeries(RecurringSeries(
            id: id, isActive: false, amount: Decimal(10), currency: "USD", category: "Entertainment",
            description: "Netflix", accountId: "a1", frequency: .monthly, startDate: start,
            lastGeneratedDate: pausedOn, kind: .subscription, status: .paused
        ))
        _ = try await store.add(Transaction(
            id: "first-\(id)", date: start, description: "Netflix", amount: 10, currency: "USD",
            type: .expense, category: "Entertainment", accountId: "a1", recurringSeriesId: id
        ))
    }

    @Test("Resuming after months records nothing for the pause", arguments: [true, false])
    func resumeAfterMonthsAddsOnlyTheNextCharge(knowsThePauseDay: Bool) async throws {
        let store = Self.makeStore()
        // A subscription paused by an earlier version has no day of the pause.
        try await Self.pausedSeries(store, id: "sub-3", pausedOn: knowsThePauseDay ? Self.startDate(monthsAgo: 3) : nil)

        try await store.resumeSubscription(id: "sub-3")

        let today = Self.df().string(from: Date())
        let added = store.transactions.filter { $0.recurringSeriesId == "sub-3" && $0.id != "first-sub-3" }
        #expect(added.count == 1, "one planned charge, none for the pause: \(added.map(\.date))")
        #expect(added.allSatisfy { $0.date > today })

        // Moving the schedule afterwards does not bring the pause back either.
        var weekly = try #require(store.seriesById["sub-3"])
        weekly.frequency = .weekly
        try await store.updateSeries(weekly)
        let afterChange = store.transactions.filter { $0.recurringSeriesId == "sub-3" && $0.id != "first-sub-3" }
        #expect(afterChange.count == 1)
        #expect(afterChange.allSatisfy { $0.date > today })
    }

    @Test("Resume, Pause and Resume again on one day record nothing for the old pause", arguments: [true, false])
    func resumePauseResume(stops: Bool) async throws {
        let store = Self.makeStore()
        try await Self.pausedSeries(store, id: "sub-5", pausedOn: Self.startDate(monthsAgo: 3))
        let today = Self.df().string(from: Date())

        try await store.resumeSubscription(id: "sub-5")
        if stops {
            try await store.stopSeries(id: "sub-5", fromDate: today)
        } else {
            try await store.pauseSubscription(id: "sub-5")
        }
        try await store.resumeSubscription(id: "sub-5")

        let added = store.transactions.filter { $0.recurringSeriesId == "sub-5" && $0.id != "first-sub-5" }
        #expect(added.count == 1, "one planned charge, none for the pause: \(added.map(\.date))")
        #expect(added.allSatisfy { $0.date > today })
    }

    @Test("A resumed subscription moved to start today is charged today")
    func resumeThenStartToday() async throws {
        let store = Self.makeStore()
        try await Self.pausedSeries(store, id: "sub-6", pausedOn: Self.startDate(monthsAgo: 3))
        let today = Self.df().string(from: Date())

        try await store.resumeSubscription(id: "sub-6")
        var moved = try #require(store.seriesById["sub-6"])
        moved.startDate = today
        try await store.updateSeries(moved)

        let added = store.transactions.filter { $0.recurringSeriesId == "sub-6" && $0.id != "first-sub-6" }.map(\.date).sorted()
        #expect(added.count == 2 && added.first == today, "today's charge and the next one: \(added)")
    }

    @Test("Resuming the same day brings back what the stop deleted")
    func resumeTheSameDayUndoesTheStop() async throws {
        let store = Self.makeStore()
        let start = Self.startDate(monthsAgo: 3)
        try await store.createSeries(RecurringSeries(
            id: "sub-4", amount: Decimal(10), currency: "USD", category: "Entertainment",
            description: "Netflix", accountId: "a1", frequency: .monthly, startDate: start,
            kind: .subscription, status: .active
        ))
        let before = store.transactions.map(\.date).sorted()
        // "Stop recurring" on the oldest charge deletes every later one.
        try await store.stopSeries(id: "sub-4", fromDate: start)
        #expect(store.transactions.count == 1)

        try await store.resumeSubscription(id: "sub-4")

        #expect(store.transactions.map(\.date).sorted() == before)
    }
}
