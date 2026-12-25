//
//  TenWardrobeStore.swift
//  Tenra
//
//  Ten's wardrobe state, one source for the wardrobe, Ten's home and the chat
//  (plan-ten-gamification.md §10): Ten's look, what it wears, what is open, the crown day, the record streak
//  (TenRecordStreak), and how many records and questions to Ten the person has made. Kept in UserDefaults under the keys the wardrobe always used, and
//  copied into every backup as `ten.json` (CloudBackupService), so restoring a backup on a new
//  phone brings it back. Not the iCloud key-value store: that needs a new entitlement and a new
//  signing profile, for a sync between two phones nobody asked for yet.
//

import Foundation
import Observation

@MainActor
@Observable
final class TenWardrobeStore {
    /// The record streak, JSON.
    nonisolated static let streakKey = "ten.recordStreak"
    /// The streak of app opens it replaced (AppStreak, until 2026-11): read once, then removed.
    nonisolated static let legacyStreakKeys = ["streak.lastDay", "streak.count", "streak.best"]
    /// Its file in a backup's folder.
    nonisolated static let backupFileName = "ten.json"
    /// The opened accessories the person has seen in the wardrobe, raw values joined by commas.
    nonisolated static let seenKey = "assistant.wardrobe.seen"

    /// How many records of their own the person made; nil until it was counted once
    /// (`seedRecords`).
    nonisolated static let recordsKey = "ten.records"
    /// How many messages the person sent to Ten.
    nonisolated static let questionsKey = "ten.questions"

    /// The look the person chose (CreatureBody's raw value); absent: the Drop.
    nonisolated static let lookKey = "ten.look"

    /// Ten's look, in the whole app.
    private(set) var look: CreatureBody
    /// The person's choice, one thing for each place at most.
    private(set) var chosen: [CreatureAccessory]
    /// The day Ten last celebrated with the person, `yyyy-MM-dd`: a crown all that day.
    private(set) var crownDay: String
    /// The accessories opened so far, raw values. Nothing in it ever closes again.
    private(set) var unlocked: Set<String>
    /// The opened accessories the wardrobe has shown since they opened: the hanger has a dot
    /// while one is not among them (plan-ten-gamification.md §7.3).
    private(set) var seen: Set<String>
    private(set) var streak: TenRecordStreak
    private(set) var records: Int
    private(set) var questions: Int
    /// Days with a record, as last counted (AppCoordinator.refreshTenWardrobe): not kept, for the
    /// Aquarium's "3 of 7".
    private(set) var recordDays = 0
    @ObservationIgnored private var hasCountedRecords: Bool

    /// Things just opened (never what is open from the start), for Ten to say so (TenMoments).
    @ObservationIgnored var onOpened: (([CreatureAccessory]) -> Void)?
    /// A look just opened, for Ten to say so.
    @ObservationIgnored var onLookOpened: ((CreatureBody) -> Void)?
    /// The look changed: what is outside the views' environment follows it (DesignKitTheme.creature:
    /// the moments' window, the pictures on notifications).
    @ObservationIgnored var onLook: ((CreatureBody) -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        look = Self.storedLook(defaults) ?? .drop
        chosen = AssistantWardrobe.chosen(defaults.string(forKey: AssistantWardrobe.choiceKey) ?? "")
        records = defaults.integer(forKey: Self.recordsKey)
        questions = defaults.integer(forKey: Self.questionsKey)
        hasCountedRecords = defaults.object(forKey: Self.recordsKey) != nil
        crownDay = defaults.string(forKey: AssistantWardrobe.crownDayKey) ?? ""
        let opened = AssistantWardrobe.decode(defaults.string(forKey: AssistantWardrobe.unlockedKey) ?? "")
        unlocked = opened
        // Before the dot existed, what was open counts as seen: no dot for old news. Kept at
        // once, so what opens later is news.
        if let stored = defaults.string(forKey: Self.seenKey) {
            seen = AssistantWardrobe.decode(stored)
        } else {
            seen = opened
            defaults.set(AssistantWardrobe.encode(opened), forKey: Self.seenKey)
        }
        streak = defaults.data(forKey: Self.streakKey)
            .flatMap { try? JSONDecoder().decode(TenRecordStreak.self, from: $0) } ?? TenRecordStreak()
        keepWhatAppOpensOpened()
    }

    // MARK: - Reading

    /// The look as it is kept, for the app's start, before there is a store; nil while none was
    /// chosen, or one this version does not know.
    nonisolated static func storedLook(_ defaults: UserDefaults = .standard) -> CreatureBody? {
        defaults.string(forKey: lookKey).flatMap(CreatureBody.init(rawValue:))
    }

    /// Open from the start, opened before, or worn now.
    func isOpen(_ look: CreatureBody) -> Bool {
        look == self.look || AssistantWardrobe.requirement(look) == .open
            || unlocked.contains(AssistantWardrobe.storedName(look))
    }

    /// Looks that opened and the wardrobe has not shown yet.
    var unseenLooks: [CreatureBody] {
        AssistantWardrobe.looks.filter {
            let name = AssistantWardrobe.storedName($0)
            return AssistantWardrobe.requirement($0) != .open && unlocked.contains(name) && !seen.contains(name)
        }
    }

    /// How far a locked look is: the days with a record.
    func progress(_ look: CreatureBody) -> (done: Int, of: Int)? {
        guard !isOpen(look), case .goalOrDays(let days) = AssistantWardrobe.requirement(look) else { return nil }
        return (done: min(max(recordDays, streak.best), days), of: days)
    }

    /// What Ten wears at `date`: the choice, with a holiday's thing or, on a day it celebrated,
    /// the crown on its head.
    func outfit(at date: Date = .now) -> [CreatureAccessory] {
        AssistantWardrobe.outfit(choice: AssistantWardrobe.encode(chosen), crownDay: crownDay, at: date)
    }

    /// What the person chose for a place.
    func chosen(in place: CreatureAccessory.Place) -> CreatureAccessory? {
        chosen.first { $0.place == place }
    }

    /// Open from the start, opened before, or worn now (the choice stays open).
    func isOpen(_ accessory: CreatureAccessory?) -> Bool {
        guard let accessory else { return true }
        return chosen.contains(accessory)
            || AssistantWardrobe.requirement(accessory) == .open
            || unlocked.contains(accessory.rawValue)
    }

    /// Opened and not yet seen in the wardrobe: the dot on the hanger. What is open from the
    /// start is never news.
    var hasUnseen: Bool { !unseen.isEmpty || !unseenLooks.isEmpty }

    /// What opened and the wardrobe has not shown yet, in the order of its cards.
    var unseen: [CreatureAccessory] {
        AssistantWardrobe.things.filter {
            unlocked.contains($0.rawValue) && !seen.contains($0.rawValue) && !Self.isOpenFromStart($0.rawValue)
        }
    }

    /// How far a locked accessory is, where there is something to count: the record streak's
    /// run, the records, the questions to Ten. nil for one that is open, or that opens at once.
    func progress(_ accessory: CreatureAccessory, at date: Date = .now,
                  calendar: Calendar = .current) -> (done: Int, of: Int)? {
        guard !isOpen(accessory) else { return nil }
        switch AssistantWardrobe.requirement(accessory) {
        case .streak(let days): return (done: min(streak.current(at: date, calendar: calendar), days), of: days)
        case .records(let count): return (done: min(records, count), of: count)
        case .questions(let count): return (done: min(questions, count), of: count)
        default: return nil
        }
    }

    private static func isOpenFromStart(_ rawValue: String) -> Bool {
        CreatureAccessory(rawValue: rawValue).map { AssistantWardrobe.requirement($0) == .open } ?? false
    }

    // MARK: - Changes

    /// The wardrobe showed what is open in a place (nil: in all of them). The hanger's dot goes
    /// once every place with something new was looked at.
    func markSeen(in place: CreatureAccessory.Place? = nil) {
        let shown = unseen.filter { place == nil || $0.place == place }
        if place == nil { markLooksSeen() }
        guard !shown.isEmpty else { return }
        seen.formUnion(shown.map(\.rawValue))
        save()
    }

    /// The wardrobe showed the looks.
    func markLooksSeen() {
        let shown = unseenLooks
        guard !shown.isEmpty else { return }
        seen.formUnion(shown.map(AssistantWardrobe.storedName))
        save()
    }

    /// Ten in another look, everywhere. A locked one is only tried on in the wardrobe.
    func choose(_ look: CreatureBody) {
        guard isOpen(look) else { return }
        seen.insert(AssistantWardrobe.storedName(look))
        let isNew = look != self.look
        self.look = look
        save()
        if isNew { onLook?(look) }
    }

    /// Picked in the wardrobe for a place; nil leaves the place empty. A locked accessory is only
    /// tried on there, never worn.
    func choose(_ accessory: CreatureAccessory?, for place: CreatureAccessory.Place) {
        guard isOpen(accessory), accessory == nil || accessory?.place == place else { return }
        let new = CreatureAccessory.outfit(chosen.filter { $0.place != place } + [accessory].compactMap { $0 })
        guard new != chosen else { return }
        chosen = new
        save()
    }

    /// "Wear it" under Ten's word of what opened (TenMoments): on at once, and no longer news. Of
    /// two for one place only one goes on; the other stays news.
    func wear(_ things: [CreatureAccessory]) {
        let open = CreatureAccessory.outfit(things.filter { isOpen($0) })
        guard !open.isEmpty else { return }
        chosen = CreatureAccessory.outfit(chosen + open)
        seen.formUnion(open.map(\.rawValue))
        save()
    }

    /// Ten celebrated a reply with the person: a crown for the rest of the day.
    func celebrate(at date: Date = .now) {
        crownDay = AssistantChatter.dayKey(date)
        save()
    }

    /// Records just added (TransactionStore.onOwnRecords, imports already left out): the
    /// person's own ones from today are counted, move the streak and may open things. A series'
    /// own payments and deposit interest are not the person's (SpendingReminderPlan.isUserRecord).
    func noteRecords(_ transactions: [Transaction], now: Date = .now, calendar: Calendar = .current) {
        let own = transactions.filter { SpendingReminderPlan.isUserRecord($0, now: now, calendar: calendar) }.count
        guard own > 0 else { return }
        records += own
        streak.record(at: now, calendar: calendar)
        save()
        refreshUnlocks(at: now, calendar: calendar)
    }

    /// The records made before the wardrobe counted them (1.13), once: an install that has been
    /// used for a while does not start from nothing.
    func seedRecords(_ count: () -> Int) {
        guard !hasCountedRecords else { return }
        hasCountedRecords = true
        records = max(records, count())
        save()
    }

    /// A message to Ten.
    func noteQuestion() {
        questions += 1
        save()
        refreshUnlocks()
    }

    /// Opens what is met now: the counts kept here, what the caller knows, the season, a holiday.
    /// Met conditions only ever add, so a caller that does not know the goals leaves them out and
    /// closes nothing.
    func refreshUnlocks(_ known: AssistantWardrobe.Earned = .init(), at date: Date = .now, calendar: Calendar = .current,
                        region: String? = Locale.current.region?.identifier) {
        var earned = known
        earned.bestStreak = streak.best
        earned.records = records
        earned.questions = questions
        if known.recordDays > 0 { recordDays = known.recordDays }
        earned.recordDays = recordDays
        let remembered = unlocked.union(chosen.map(\.rawValue)).union([AssistantWardrobe.storedName(look)])
        let looks = AssistantWardrobe.openLooks(remembered: remembered, earned: earned)
        let open = AssistantWardrobe.unlocked(remembered: remembered, earned: earned, at: date, calendar: calendar, region: region)
            .union(looks)
        guard open != unlocked else { return }
        let new = AssistantWardrobe.things.filter {
            open.contains($0.rawValue) && !remembered.contains($0.rawValue) && !Self.isOpenFromStart($0.rawValue)
        }
        let newLooks = AssistantWardrobe.looks.filter {
            let name = AssistantWardrobe.storedName($0)
            return AssistantWardrobe.requirement($0) != .open && open.contains(name) && !remembered.contains(name)
        }
        unlocked = open
        save()
        if !new.isEmpty { onOpened?(new) }
        newLooks.forEach { onLookOpened?($0) }
    }

    // MARK: - Backup

    /// What a backup keeps of the wardrobe.
    nonisolated struct Snapshot: Codable, Equatable, Sendable {
        /// Raw values joined by commas; one alone in a backup made before 1.13.
        var choice: String
        var crownDay: String
        var unlocked: [String]
        var streak: TenRecordStreak
        /// nil in a backup made before the hanger's dot.
        var seen: [String]? = nil
        /// nil in a backup made before 1.13.
        var records: Int? = nil
        var questions: Int? = nil
        /// nil in a backup made before the looks, or while none was chosen.
        var look: String? = nil
    }

    /// `ten.json` for a new backup.
    func backupData() -> Data? {
        try? JSONEncoder().encode(Snapshot(choice: AssistantWardrobe.encode(chosen), crownDay: crownDay,
                                           unlocked: unlocked.sorted(), streak: streak, seen: seen.sorted(),
                                           records: hasCountedRecords ? records : nil, questions: questions,
                                           look: look == .drop ? nil : look.rawValue))
    }

    /// A restored backup's `ten.json`. Nothing earned is lost on either side: what is open
    /// joins, the longer best run and the larger counts stay, the run with the later day goes on,
    /// the choice here stays unless there is none, the look here unless it is the Drop.
    func merge(backup data: Data) {
        guard let saved = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        unlocked.formUnion(saved.unlocked)
        // A backup from before the dot: what it opened was seen on the phone that made it.
        seen.formUnion(saved.seen ?? saved.unlocked)
        if chosen.isEmpty { chosen = AssistantWardrobe.chosen(saved.choice) }
        records = max(records, saved.records ?? 0)
        questions = max(questions, saved.questions ?? 0)
        // A backup made before the records were counted: they are counted again, with its own.
        if saved.records == nil { hasCountedRecords = false }
        if saved.crownDay > crownDay { crownDay = saved.crownDay }
        var run = saved.streak.lastDay > streak.lastDay ? saved.streak : streak
        run.best = max(run.best, streak.best, saved.streak.best)
        streak = run
        let before = look
        if look == .drop, let kept = saved.look.flatMap(CreatureBody.init(rawValue:)) { look = kept }
        save()
        if look != before { onLook?(look) }
    }

    // MARK: - Storage

    /// The streak of app opens is gone (§7.1, R3): what it opened stays open, its run does not
    /// carry over, and the record streak starts from zero.
    private func keepWhatAppOpensOpened() {
        guard Self.legacyStreakKeys.contains(where: { defaults.object(forKey: $0) != nil }) else { return }
        let best = max(defaults.integer(forKey: "streak.best"), defaults.integer(forKey: "streak.count"))
        for accessory in AssistantWardrobe.things {
            if case .streak(let days) = AssistantWardrobe.requirement(accessory), best >= days {
                unlocked.insert(accessory.rawValue)
            }
        }
        Self.legacyStreakKeys.forEach(defaults.removeObject(forKey:))
        save()
    }

    private func save() {
        if look == .drop {
            defaults.removeObject(forKey: Self.lookKey)
        } else {
            defaults.set(look.rawValue, forKey: Self.lookKey)
        }
        defaults.set(AssistantWardrobe.encode(chosen), forKey: AssistantWardrobe.choiceKey)
        // Absent until the records were counted once (`seedRecords`), so that count is not lost.
        if hasCountedRecords {
            defaults.set(records, forKey: Self.recordsKey)
        } else {
            defaults.removeObject(forKey: Self.recordsKey)
        }
        defaults.set(questions, forKey: Self.questionsKey)
        defaults.set(crownDay, forKey: AssistantWardrobe.crownDayKey)
        defaults.set(AssistantWardrobe.encode(unlocked), forKey: AssistantWardrobe.unlockedKey)
        defaults.set(AssistantWardrobe.encode(seen), forKey: Self.seenKey)
        defaults.set(try? JSONEncoder().encode(streak), forKey: Self.streakKey)
    }
}
