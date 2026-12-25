//
//  TenWardrobeStoreTests.swift
//  TenraTests
//
//  Ten's wardrobe state (plan-ten-gamification.md §7.1, §10): the record streak and its day off,
//  what counts as the person's record, what the old streak of app opens leaves open, the merge
//  of a restored backup, and the store hook that keeps imports out of the streak.
//

import Testing
import Foundation
@testable import Tenra

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

private func record(_ streak: inout TenRecordStreak, _ days: [Int]) {
    for day in days { streak.record(at: noon(2026, 10, day), calendar: utc) }
}

@MainActor
@Suite("Ten's record streak")
struct TenRecordStreakTests {

    @Test("The next day adds one, the same day keeps the run, two days missed start again")
    func basics() {
        var streak = TenRecordStreak()
        record(&streak, [10, 11, 11, 12])
        #expect(streak.count == 3)
        record(&streak, [15])
        #expect(streak.count == 1)
        #expect(streak.best == 3)
    }

    @Test("One missed day is a day off: the run goes on, the missed day adds nothing")
    func dayOff() {
        var streak = TenRecordStreak()
        record(&streak, [10, 11, 13])
        #expect(streak.count == 3)
        #expect(streak.dayOff == "2026-10-12")
    }

    @Test("A second day off within a week breaks the run")
    func secondDayOffBreaks() {
        var streak = TenRecordStreak()
        record(&streak, [10, 11, 13, 14, 16])
        #expect(streak.count == 1)
        #expect(streak.dayOff == "")
        #expect(streak.best == 4)
    }

    @Test("A day off a week after the last one is fine")
    func dayOffAWeekLater() {
        var streak = TenRecordStreak()
        record(&streak, [10, 11, 13, 14, 15, 16, 17, 18, 20])
        #expect(streak.count == 9)
        #expect(streak.dayOff == "2026-10-19")
    }

    @Test("The run stands while today's record can still continue it")
    func current() {
        var streak = TenRecordStreak()
        record(&streak, [10, 11, 12])
        #expect(streak.current(at: noon(2026, 10, 13), calendar: utc) == 3)
        #expect(streak.current(at: noon(2026, 10, 14), calendar: utc) == 3)   // yesterday can be a day off
        #expect(streak.current(at: noon(2026, 10, 15), calendar: utc) == 0)
        #expect(TenRecordStreak().current(at: noon(2026, 10, 15), calendar: utc) == 0)
    }
}

@MainActor
@Suite("Ten's wardrobe store")
struct TenWardrobeStoreTests {

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
    }

    private func expense(createdAt: Date, seriesId: String? = nil, type: TransactionType = .expense) -> Transaction {
        Transaction(id: UUID().uuidString, date: "2026-10-10", description: "coffee", amount: 1500, currency: "KZT",
                    type: type, category: "Food", recurringSeriesId: seriesId,
                    createdAt: createdAt.timeIntervalSince1970)
    }

    @Test("What the streak of app opens opened stays open; its run does not carry over")
    func keepsWhatAppOpensOpened() {
        let defaults = defaults()
        defaults.set(31, forKey: "streak.best")
        defaults.set(2, forKey: "streak.count")
        defaults.set("2026-10-01", forKey: "streak.lastDay")
        let store = TenWardrobeStore(defaults: defaults)
        #expect(store.unlocked.isSuperset(of: ["sunglasses", "sleepMask"]))
        #expect(store.streak == TenRecordStreak())
        #expect(defaults.object(forKey: "streak.best") == nil)
        // Read again: nothing to migrate twice, the open accessories are stored.
        #expect(TenWardrobeStore(defaults: defaults).unlocked == store.unlocked)
    }

    @Test("A week of the old streak opens only the sunglasses")
    func oldWeek() {
        let defaults = defaults()
        defaults.set(7, forKey: "streak.best")
        let store = TenWardrobeStore(defaults: defaults)
        #expect(store.unlocked.contains("sunglasses"))
        #expect(!store.unlocked.contains("sleepMask"))
    }

    @Test("Only the person's own records from today move the streak")
    func whatCounts() {
        let store = TenWardrobeStore(defaults: defaults())
        let now = noon(2026, 10, 10)
        store.noteRecords([expense(createdAt: now, seriesId: "s1")], now: now, calendar: utc)
        store.noteRecords([expense(createdAt: now, type: .depositInterestAccrual)], now: now, calendar: utc)
        store.noteRecords([expense(createdAt: noon(2026, 10, 9))], now: now, calendar: utc)
        #expect(store.streak.count == 0)
        store.noteRecords([expense(createdAt: now)], now: now, calendar: utc)
        #expect(store.streak.count == 1)
    }

    @Test("Seven days of records open the sunglasses without a visit to the wardrobe")
    func weekOpensSunglasses() {
        let store = TenWardrobeStore(defaults: defaults())
        for day in 1...7 {
            let now = noon(2026, 10, day)
            store.noteRecords([expense(createdAt: now)], now: now, calendar: utc)
        }
        #expect(store.streak.best == 7)
        #expect(store.unlocked.contains("sunglasses"))
        #expect(!store.unlocked.contains("sleepMask"))
    }

    @Test("A locked accessory is never worn; an open one is kept")
    func choose() {
        let defaults = defaults()
        let store = TenWardrobeStore(defaults: defaults)
        store.choose(.crown, for: .head)
        #expect(store.chosen.isEmpty)
        store.choose(.beanie, for: .head)
        #expect(TenWardrobeStore(defaults: defaults).chosen == [.beanie])
        #expect(TenWardrobeStore(defaults: defaults).outfit(at: noon(2026, 10, 15)) == [.beanie])
    }

    @Test("One thing in each place; a choice for one place leaves the others")
    func places() {
        let defaults = defaults()
        let store = TenWardrobeStore(defaults: defaults)
        store.choose(.beanie, for: .head)
        store.choose(.glasses, for: .face)
        store.choose(.headphones, for: .head)
        // A thing belongs to its own place only.
        store.choose(.glasses, for: .neck)
        #expect(Set(TenWardrobeStore(defaults: defaults).chosen) == [.headphones, .glasses])
        #expect(store.chosen(in: .face) == .glasses)
        store.choose(nil, for: .face)
        #expect(TenWardrobeStore(defaults: defaults).chosen == [.headphones])
    }

    @Test("A single accessory chosen before 1.13 is still worn")
    func oldChoice() {
        let defaults = defaults()
        defaults.set("sunglasses", forKey: AssistantWardrobe.choiceKey)
        #expect(TenWardrobeStore(defaults: defaults).chosen == [.sunglasses])
    }

    /// The keys are written out on purpose: they are what a phone with 1.12 has on it.
    @Test("An update from 1.12 keeps what Ten wore and earned, and counts the records already there")
    func updateFrom112() throws {
        let defaults = defaults()
        defaults.set("sunglasses", forKey: "assistant.accessory")
        defaults.set("2026-12-20", forKey: "assistant.crownDay")
        defaults.set("beanie,glasses,headphones,partyHat,sunglasses", forKey: "assistant.wardrobe.unlocked")
        defaults.set("beanie,glasses,headphones,partyHat,sunglasses", forKey: "assistant.wardrobe.seen")
        defaults.set(Data(#"{"lastDay":"2026-12-24","count":9,"best":12,"dayOff":""}"#.utf8), forKey: "ten.recordStreak")

        let store = TenWardrobeStore(defaults: defaults)
        var told: [[CreatureAccessory]] = []
        store.onOpened = { told.append($0) }
        #expect(store.look == .drop)
        #expect(store.chosen == [.sunglasses])
        #expect(store.crownDay == "2026-12-20")
        #expect(store.streak.best == 12)
        #expect(!store.hasUnseen)

        store.seedRecords { 120 }
        let known = AssistantWardrobe.Earned(recordDays: 40, hasGoal: true, hasBudget: true)
        store.refreshUnlocks(known, at: noon(2026, 12, 25), calendar: utc, region: "KZ")
        store.refreshUnlocks(known, at: noon(2026, 12, 25), calendar: utc, region: "KZ")
        // What the new version opens is told once; what 1.12 had opened is not news again.
        #expect(told.count == 1)
        #expect(Set(told.flatMap { $0 }) == [.scarf, .bowTie, .cape, .piggyBank])
        #expect(store.isOpen(.aquarium))
        #expect(store.chosen == [.sunglasses])

        // The next launch reads the same.
        let again = TenWardrobeStore(defaults: defaults)
        #expect(again.unlocked == store.unlocked)
        #expect(again.records == 120)
        #expect(again.streak == store.streak)
        #expect(again.chosen == [.sunglasses])
    }

    @Test("A backup made by 1.12 restores into this version")
    func backupFrom112() {
        let store = TenWardrobeStore(defaults: defaults())
        store.merge(backup: Data(#"""
        {"choice":"sunglasses","crownDay":"2026-12-20","unlocked":["glasses","sunglasses"],"seen":["glasses","sunglasses"],
         "streak":{"lastDay":"2026-12-24","count":9,"best":12,"dayOff":""}}
        """#.utf8))
        #expect(store.chosen == [.sunglasses])
        #expect(store.unlocked.isSuperset(of: ["glasses", "sunglasses"]))
        #expect(store.streak.best == 12)
        #expect(store.look == .drop)
    }

    @Test("Records are counted from what was there, once, then one by one")
    func records() {
        let defaults = defaults()
        let store = TenWardrobeStore(defaults: defaults)
        store.seedRecords { 3 }
        let now = noon(2026, 10, 10)
        store.noteRecords([expense(createdAt: now), expense(createdAt: now, seriesId: "s1")], now: now, calendar: utc)
        #expect(store.records == 4)
        #expect(store.progress(.bowTie)?.done == 4)
        let again = TenWardrobeStore(defaults: defaults)
        again.seedRecords { 100 }
        #expect(again.records == 4)
        again.noteRecords([expense(createdAt: now)], now: now, calendar: utc)
        #expect(again.unlocked.contains("bowTie"))
        #expect(!again.unlocked.contains("cape"))
    }

    @Test("Ten questions open the scholar's cap")
    func questions() {
        let defaults = defaults()
        let store = TenWardrobeStore(defaults: defaults)
        for _ in 1...9 { store.noteQuestion() }
        #expect(!store.unlocked.contains("scholarCap"))
        #expect(store.progress(.scholarCap)?.of == 10)
        TenWardrobeStore(defaults: defaults).noteQuestion()
        #expect(TenWardrobeStore(defaults: defaults).unlocked.contains("scholarCap"))
    }

    @Test("What opens is told once, together, without what is open from the start; it can be put on")
    func opened() {
        let store = TenWardrobeStore(defaults: defaults())
        var told: [[CreatureAccessory]] = []
        store.onOpened = { told.append($0) }
        let known = AssistantWardrobe.Earned(hasGoal: true, hasBudget: true)
        store.refreshUnlocks(known, at: noon(2026, 10, 10), calendar: utc, region: "KZ")
        store.refreshUnlocks(known, at: noon(2026, 10, 10), calendar: utc, region: "KZ")
        #expect(told == [[.partyHat, .piggyBank]])
        #expect(store.unseen == [.partyHat, .piggyBank])
        store.choose(.glasses, for: .face)
        store.wear([.partyHat, .piggyBank, .crown])
        #expect(Set(store.chosen) == [.partyHat, .piggyBank, .glasses])
        #expect(store.unseen.isEmpty)
    }

    @Test("Of two opened for one place one goes on, the other stays news; a place looked at is seen")
    func twoForOnePlace() {
        let store = TenWardrobeStore(defaults: defaults())
        store.seedRecords { 50 }
        store.refreshUnlocks(at: noon(2026, 12, 24), calendar: utc, region: "KZ")
        #expect(store.unseen == [.scarf, .bowTie, .cape])
        store.wear([.scarf, .bowTie])
        #expect(store.chosen == [.bowTie])
        #expect(store.unseen == [.scarf, .cape])
        store.markSeen(in: .back)
        #expect(store.unseen == [.scarf])
        store.markSeen(in: .neck)
        #expect(!store.hasUnseen)
    }

    @Test("A celebrated day puts the crown on for that day only")
    func crown() {
        let store = TenWardrobeStore(defaults: defaults())
        store.celebrate(at: .now)
        #expect(store.outfit() == [.crown] || AssistantWardrobe.holiday(at: .now) != nil)
        #expect(!store.outfit(at: .now.addingTimeInterval(3 * 86_400)).contains(.crown))
    }

    @Test("A restored backup loses nothing earned on either side")
    func merge() throws {
        let backup = TenWardrobeStore(defaults: defaults())
        for day in 1...7 {
            let now = noon(2026, 10, day)
            backup.noteRecords([expense(createdAt: now)], now: now, calendar: utc)
        }
        backup.seedRecords { 20 }
        backup.noteQuestion()
        backup.choose(.sunglasses, for: .face)
        let data = try #require(backup.backupData())

        let phone = TenWardrobeStore(defaults: defaults())
        let now = noon(2026, 10, 20)
        phone.noteRecords([expense(createdAt: now)], now: now, calendar: utc)
        phone.merge(backup: data)

        #expect(phone.unlocked.contains("sunglasses"))
        #expect(phone.chosen == [.sunglasses])
        #expect(phone.records == 20)
        #expect(phone.questions == 1)
        #expect(phone.streak.best == 7)
        #expect(phone.streak.lastDay == "2026-10-20")   // the later run goes on
        #expect(phone.streak.count == 1)
    }
}

@MainActor
@Suite(.sharedProcessState)
struct TenRecordWiringTests {

    private static func makeStore() -> TransactionStore {
        let repo = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        return TransactionStore(repository: repo, balanceCoordinator: BalanceCoordinator(repository: repo),
                                recurringStore: RecurringStore(repository: repo))
    }

    private static func expense(id: String) -> Transaction {
        Transaction(id: id, date: "2026-11-05", description: "coffee", amount: 1500, currency: "KZT",
                    type: .expense, category: "")
    }

    @Test("A record and a voice batch reach the streak's hook")
    func ownRecords() async throws {
        let store = Self.makeStore()
        var own: [[String]] = []
        store.onOwnRecords = { own.append($0.map(\.id)) }
        _ = try await store.add(Self.expense(id: "t1"))
        try await store.addBatch([Self.expense(id: "a"), Self.expense(id: "b")])
        #expect(own == [["t1"], ["a", "b"]])
    }

    @Test("A statement's rows reach the reminder but never the streak")
    func statementIsNotARecord() async throws {
        let store = Self.makeStore()
        var own: [[String]] = []
        var all: [[String]] = []
        store.onOwnRecords = { own.append($0.map(\.id)) }
        store.onRecorded = { all.append($0.map(\.id)) }
        await ImportCommitter.commit([.add(Self.expense(id: "s1"), subcategoryIds: [])], store: store,
                                     categories: nil, balance: nil)
        #expect(all == [["s1"]])
        #expect(own.isEmpty)
        #expect(!store.isCommittingImport)
    }

    @Test("Rows a CSV import adds never reach the streak")
    func csvIsNotARecord() async throws {
        let store = Self.makeStore()
        var own: [[String]] = []
        store.onOwnRecords = { own.append($0.map(\.id)) }
        store.isImporting = true
        try await store.addBatch([Self.expense(id: "c1")])
        store.isImporting = false
        #expect(own.isEmpty)
    }
}

@MainActor
@Suite("Ten's looks")
struct TenLookTests {

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
    }

    @Test("Three looks are open from the start; the Drop until one is chosen")
    func openFromStart() {
        let defaults = defaults()
        let store = TenWardrobeStore(defaults: defaults)
        #expect(store.look == .drop)
        #expect(TenWardrobeStore.storedLook(defaults) == nil)
        #expect(AssistantWardrobe.looks.filter { store.isOpen($0) } == [.drop, .slime, .spark])
        var told: [CreatureBody] = []
        store.onLook = { told.append($0) }
        store.choose(.spark)
        store.choose(.spark)
        store.choose(.aquarium)
        #expect(store.look == .spark)
        #expect(told == [.spark])
        #expect(TenWardrobeStore.storedLook(defaults) == .spark)
        #expect(TenWardrobeStore(defaults: defaults).look == .spark)
        // An open look is never news.
        #expect(!store.hasUnseen)
    }

    @Test("A first goal or 7 days with records opens the Aquarium, told once, and it stays open")
    func aquarium() {
        let defaults = defaults()
        let store = TenWardrobeStore(defaults: defaults)
        var opened: [CreatureBody] = []
        store.onLookOpened = { opened.append($0) }
        store.refreshUnlocks(.init(recordDays: 6), at: noon(2026, 10, 10), calendar: utc, region: "KZ")
        #expect(!store.isOpen(.aquarium))
        #expect(store.progress(.aquarium)?.done == 6)
        #expect(store.progress(.aquarium)?.of == 7)
        #expect(store.progress(.slime) == nil)
        store.refreshUnlocks(.init(recordDays: 7), at: noon(2026, 10, 10), calendar: utc, region: "KZ")
        store.refreshUnlocks(at: noon(2026, 10, 11), calendar: utc, region: "KZ")
        #expect(opened == [.aquarium])
        #expect(store.unseenLooks == [.aquarium])
        #expect(store.hasUnseen)
        // Shown with the looks, not with a place's things.
        store.markSeen(in: .head)
        #expect(store.hasUnseen)
        store.markLooksSeen()
        #expect(!store.hasUnseen)
        #expect(TenWardrobeStore(defaults: defaults).isOpen(.aquarium))

        let withGoal = TenWardrobeStore(defaults: self.defaults())
        withGoal.refreshUnlocks(.init(hasGoal: true), at: noon(2026, 10, 10), calendar: utc, region: "KZ")
        #expect(withGoal.isOpen(.aquarium))
        #expect(!withGoal.unseen.contains { AssistantWardrobe.name($0).isEmpty })
    }

    @Test("Days with a record: one for each day, a series' payments left out")
    func recordDays() {
        func made(_ day: Int, hour: Double = 0, seriesId: String? = nil) -> Transaction {
            Transaction(id: UUID().uuidString, date: "2026-10-10", description: "", amount: 1, currency: "KZT",
                        type: .expense, category: "Food", recurringSeriesId: seriesId,
                        createdAt: noon(2026, 10, day).timeIntervalSince1970 + hour * 3600 + 0.004)
        }
        #expect(AssistantWardrobe.recordDays([], calendar: utc) == 0)
        #expect(AssistantWardrobe.recordDays([made(1), made(1), made(3), made(4, seriesId: "s")], calendar: utc) == 2)
        // Rows of an imported table stand at the midnight of their own dates.
        let rows = (1...9).map { made($0, hour: -12) }
        #expect(AssistantWardrobe.recordDays(rows + [made(3)], calendar: utc) == 1)
    }

    @Test("A backup keeps the look; a restored one is worn unless another was chosen here")
    func backup() throws {
        let made = TenWardrobeStore(defaults: defaults())
        made.refreshUnlocks(.init(hasGoal: true), at: noon(2026, 10, 10), calendar: utc)
        made.choose(.aquarium)
        let data = try #require(made.backupData())

        let phone = TenWardrobeStore(defaults: defaults())
        var told: [CreatureBody] = []
        phone.onLook = { told.append($0) }
        phone.merge(backup: data)
        #expect(phone.look == .aquarium)
        #expect(told == [.aquarium])
        #expect(phone.isOpen(.aquarium))

        let other = TenWardrobeStore(defaults: defaults())
        other.choose(.slime)
        other.merge(backup: data)
        #expect(other.look == .slime)
        #expect(other.isOpen(.aquarium))

        // Made before the looks.
        let old = try JSONEncoder().encode(TenWardrobeStore.Snapshot(choice: "", crownDay: "", unlocked: [], streak: TenRecordStreak()))
        phone.merge(backup: old)
        #expect(phone.look == .aquarium)
    }
}

@MainActor
@Suite("Ten's wardrobe news")
struct TenWardrobeNewsTests {

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
    }

    private func expense(createdAt: Date) -> Transaction {
        Transaction(id: UUID().uuidString, date: "2026-10-10", description: "coffee", amount: 1500, currency: "KZT",
                    type: .expense, category: "Food", createdAt: createdAt.timeIntervalSince1970)
    }

    @Test("A newly opened accessory puts a dot on the hanger until the wardrobe shows it")
    func dot() {
        let defaults = defaults()
        let store = TenWardrobeStore(defaults: defaults)
        store.refreshUnlocks(at: noon(2026, 10, 10), calendar: utc)
        // What is open from the start is never news.
        #expect(!store.hasUnseen)
        store.refreshUnlocks(.init(hasGoal: true), at: noon(2026, 10, 10), calendar: utc)
        #expect(store.hasUnseen)
        #expect(TenWardrobeStore(defaults: defaults).hasUnseen)
        store.markSeen()
        #expect(!store.hasUnseen)
        #expect(!TenWardrobeStore(defaults: defaults).hasUnseen)
    }

    @Test("Nauryz opens the taqiya on the day, without a visit to the wardrobe")
    func nauryz() {
        let store = TenWardrobeStore(defaults: defaults())
        store.refreshUnlocks(at: noon(2027, 3, 22), calendar: utc)
        #expect(store.unlocked.contains("taqiya"))
        #expect(store.hasUnseen)
    }

    @Test("What was open before the dot is not news; what opens after it is")
    func before() {
        let defaults = defaults()
        defaults.set("glasses,partyHat", forKey: AssistantWardrobe.unlockedKey)
        let store = TenWardrobeStore(defaults: defaults)
        #expect(!store.hasUnseen)
        store.refreshUnlocks(.init(hasGoal: true, hasReachedGoal: true), at: noon(2026, 10, 10), calendar: utc)
        #expect(store.hasUnseen)
        #expect(TenWardrobeStore(defaults: defaults).hasUnseen)
    }

    @Test("A locked accessory shows how far the current run is; an open one or a goal's, nothing")
    func progress() {
        let store = TenWardrobeStore(defaults: defaults())
        for day in 1...4 {
            let now = noon(2026, 10, day)
            store.noteRecords([expense(createdAt: now)], now: now, calendar: utc)
        }
        let day = noon(2026, 10, 4)
        #expect(store.progress(.sunglasses, at: day, calendar: utc)?.done == 4)
        #expect(store.progress(.sunglasses, at: day, calendar: utc)?.of == 7)
        #expect(store.progress(.sleepMask, at: day, calendar: utc)?.of == 30)
        // The run broken: back to nothing.
        #expect(store.progress(.sunglasses, at: noon(2026, 10, 9), calendar: utc)?.done == 0)
        #expect(store.progress(.crown, at: day, calendar: utc) == nil)
        #expect(store.progress(.glasses, at: day, calendar: utc) == nil)
        // The tile's words: the condition, then the count.
        #expect(AssistantWardrobeView.condition(.sunglasses, progress: nil) == AssistantWardrobe.condition(.sunglasses))
        let withCount = AssistantWardrobeView.condition(.sunglasses, progress: (done: 4, of: 7))
        #expect(withCount.hasPrefix(AssistantWardrobe.condition(.sunglasses)))
        #expect(withCount.contains("4") && withCount.contains("7"))
    }

    @Test("A backup keeps what was seen; one made before the dot counts what it opened as seen")
    func backup() throws {
        let made = TenWardrobeStore(defaults: defaults())
        made.refreshUnlocks(.init(hasGoal: true), at: noon(2026, 10, 10), calendar: utc)
        let unseen = try #require(made.backupData())
        let phone = TenWardrobeStore(defaults: defaults())
        phone.merge(backup: unseen)
        #expect(phone.hasUnseen)

        let old = try JSONEncoder().encode(TenWardrobeStore.Snapshot(choice: "", crownDay: "", unlocked: ["partyHat"],
                                                                     streak: TenRecordStreak()))
        let other = TenWardrobeStore(defaults: defaults())
        other.merge(backup: old)
        #expect(other.unlocked.contains("partyHat"))
        #expect(!other.hasUnseen)
        // Its records were never counted: they are, once they are read.
        other.seedRecords { 12 }
        #expect(other.records == 12)
    }
}
