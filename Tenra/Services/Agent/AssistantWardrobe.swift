//
//  AssistantWardrobe.swift
//  Tenra
//
//  The wardrobe's catalogue and rules, no state (that is TenWardrobeStore): what Ten wears, one
//  thing in each place (DesignKit's CreatureAccessory.Place: the head, the face, the neck, behind,
//  beside). On a holiday it dresses up on its own: a party hat from New Year's Eve to 2 January, a
//  taqiya for Nauryz (21 to 23 March); on a day it celebrated a reply with the person it wears a
//  crown. Each takes only the head: the rest stays as the person chose in Ten's wardrobe (a hanger
//  at the top right of the assistant's home).
//
//  Unlocking (docs/plan-ten-gamification.md §7.2): glasses, headphones and the beanie from the
//  start; the scarf in winter; the bow tie for 5 records of the person's own and the cape for 50;
//  sunglasses for 7 days in a row with a record, the sleep mask for 30, the star glasses for 100
//  (TenRecordStreak); the piggy bank for a first budget, the top hat for a month inside the budgets
//  (TenMomentRules.budgetMonthKept); the scholar's cap for 10 questions to Ten; the party hat for a
//  first goal, the crown for a goal reached; the taqiya on Nauryz. Once open, a thing stays open (a
//  deleted goal does not lock it again). The holidays and the crown day dress Ten whatever is open;
//  the wardrobe shows the rest dim, with a lock and what opens it.
//
//  A new thing is one entry of `catalogue` with its name and its line in Localizable.strings
//  (`assistant.wardrobe.<raw value>` and `….line`); how it is drawn, where it sits and what Ten does
//  in it is DesignKit's (CreatureAccessory.traits).
//
//  Ten's looks (DesignKit's CreatureBody) are chosen here too: the Drop, the Slime and the Spark
//  from the start, the Aquarium for a first goal or 7 days with records.
//

import SwiftUI

/// A thing of the wardrobe and all there is to it in Tenra.
struct WardrobeThing {
    let accessory: CreatureAccessory
    /// What opens it.
    let opens: AssistantWardrobe.Requirement
    /// What Ten daydreams of in it, SF Symbols.
    var pictures: [String] = []
    /// What Ten says about it, if it is alive.
    var companion: TenCompanion?
    /// Looks its line would be untrue in: they have one of their own, `<line>.<look>` (a flame is not
    /// cold, the Aquarium has the fish already).
    var ownLines: Set<CreatureBody> = []

    init(_ accessory: CreatureAccessory, _ opens: AssistantWardrobe.Requirement, pictures: [String] = [],
         companion: TenCompanion? = nil, ownLines: Set<CreatureBody> = []) {
        self.accessory = accessory
        self.opens = opens
        self.pictures = pictures
        self.companion = companion
        self.ownLines = ownLines
    }

    var nameKey: String { "assistant.wardrobe.\(accessory.rawValue)" }
    /// What Ten says when it puts it on, and now and then when tapped in it, with the movement the
    /// thing brings.
    func line(in look: CreatureBody) -> TenLine {
        let key = "\(nameKey).line" + (ownLines.contains(look) ? ".\(look.rawValue)" : "")
        return TenLine(key, accessory.habit.map { CreatureGesture.habit($0) })
    }
}

enum AssistantWardrobe {
    /// The person's choice: raw values of `CreatureAccessory` joined by commas, one for each place
    /// (one alone until 1.13), empty for nothing.
    static let choiceKey = "assistant.accessory"
    /// The day Ten last celebrated with the person, `yyyy-MM-dd` (AssistantChatter.dayKey).
    static let crownDayKey = "assistant.crownDay"
    /// The accessories already opened, their raw values joined by commas.
    static let unlockedKey = "assistant.wardrobe.unlocked"

    /// The places, in the order of the wardrobe's tabs.
    static let places: [CreatureAccessory.Place] = [.head, .face, .neck, .back, .beside]

    /// What the wardrobe offers, in the order of its cards. A list of its own, not DesignKit's
    /// `allCases`: a thing DesignKit adds joins the wardrobe with its condition and its strings.
    static let catalogue: [WardrobeThing] = [
        WardrobeThing(.headphones, .open, pictures: ["music.note"]),
        WardrobeThing(.beanie, .open, pictures: ["snowflake"], ownLines: [.spark]),
        WardrobeThing(.partyHat, .firstGoal, pictures: ["party.popper.fill"]),
        WardrobeThing(.scholarCap, .questions(10), pictures: ["book.fill"]),
        WardrobeThing(.topHat, .budgetMonth, pictures: ["theatermasks.fill"]),
        WardrobeThing(.crown, .goalReached, pictures: ["crown.fill"]),
        WardrobeThing(.taqiya, .nauryz, pictures: ["sun.max.fill"]),
        WardrobeThing(.glasses, .open, pictures: ["book.fill"]),
        WardrobeThing(.sunglasses, .streak(7), pictures: ["beach.umbrella.fill"]),
        WardrobeThing(.sleepMask, .streak(30), pictures: ["bed.double.fill"]),
        WardrobeThing(.starGlasses, .streak(100), pictures: ["music.mic"]),
        WardrobeThing(.scarf, .winter, pictures: ["snowflake"]),
        WardrobeThing(.bowTie, .records(5), pictures: ["theatermasks.fill"]),
        WardrobeThing(.cape, .records(50), pictures: ["bolt.fill"]),
        WardrobeThing(.piggyBank, .firstBudget, pictures: ["banknote.fill"], companion: .piggy, ownLines: [.aquarium]),
    ]

    static let things: [CreatureAccessory] = catalogue.map(\.accessory)

    static func entry(_ accessory: CreatureAccessory) -> WardrobeThing? {
        catalogue.first { $0.accessory == accessory }
    }

    /// Ten's line about a thing.
    static func line(_ accessory: CreatureAccessory, in look: CreatureBody) -> TenLine? { entry(accessory)?.line(in: look) }

    static func things(in place: CreatureAccessory.Place) -> [CreatureAccessory] {
        things.filter { $0.place == place }
    }

    /// What opens an accessory.
    enum Requirement: Equatable {
        case open
        /// A first goal, or so many days with a record, in a row or not.
        case goalOrDays(Int)
        case streak(Int)
        /// Records of the person's own: no imports, no payments of a series.
        case records(Int)
        /// Messages to Ten.
        case questions(Int)
        case firstGoal
        case goalReached
        case firstBudget
        case budgetMonth
        case winter
        case nauryz
    }

    /// A thing that is not in the catalogue is never offered and never open.
    static func requirement(_ accessory: CreatureAccessory) -> Requirement {
        entry(accessory)?.opens ?? .goalReached
    }

    /// What the person has earned, as far as the wardrobe counts it. What a caller does not know
    /// it leaves false or 0: nothing closes for it.
    struct Earned: Equatable {
        var bestStreak = 0
        var records = 0
        var questions = 0
        /// Days on which the person recorded something.
        var recordDays = 0
        var hasGoal = false
        var hasReachedGoal = false
        var hasBudget = false
        var hasBudgetMonth = false
    }

    /// What is open now, given what was opened before: newly met requirements join it.
    static func unlocked(remembered: Set<String>, earned: Earned, at date: Date, calendar: Calendar = .current,
                         region: String? = Locale.current.region?.identifier) -> Set<String> {
        var open = remembered
        for accessory in things where isMet(requirement(accessory), earned: earned, at: date, calendar: calendar, region: region) {
            open.insert(accessory.rawValue)
        }
        return open
    }

    private static func isMet(_ requirement: Requirement, earned: Earned, at date: Date, calendar: Calendar, region: String?) -> Bool {
        switch requirement {
        case .open: true
        case .goalOrDays(let days): earned.hasGoal || max(earned.recordDays, earned.bestStreak) >= days
        case .streak(let days): earned.bestStreak >= days
        case .records(let count): earned.records >= count
        case .questions(let count): earned.questions >= count
        case .firstGoal: earned.hasGoal
        case .goalReached: earned.hasReachedGoal
        case .firstBudget: earned.hasBudget
        case .budgetMonth: earned.hasBudgetMonth
        case .winter: isWinter(at: date, region: region, calendar: calendar)
        case .nauryz: holiday(at: date, calendar: calendar) == .taqiya
        }
    }

    /// Days on which the person added a record of their own. A row of an imported table is no day: it is
    /// stamped with the midnight of its own date and its row's milliseconds (EntityMappingService).
    static func recordDays(_ transactions: [Transaction], calendar: Calendar = .current) -> Int {
        var days = Set<Int>()
        for transaction in transactions where transaction.recurringSeriesId == nil && transaction.type != .depositInterestAccrual {
            let made = Date(timeIntervalSince1970: transaction.createdAt)
            let local = transaction.createdAt + TimeInterval(calendar.timeZone.secondsFromGMT(for: made))
            let day = (local / 86_400).rounded(.down)
            guard local - day * 86_400 >= importedRowsEnd else { continue }
            days.insert(Int(day))
        }
        return days.count
    }

    /// How far past midnight the rows of an imported table reach, in seconds: 60 000 of them.
    private static let importedRowsEnd: TimeInterval = 60

    /// Where winter is in June, July and August.
    private static let southern: Set<String> = [
        "AR", "AU", "BO", "BR", "BW", "CL", "LS", "MG", "MU", "MZ", "NA", "NZ", "PE", "PY", "SZ", "UY", "ZA", "ZM", "ZW",
    ]

    static func isWinter(at date: Date, region: String?, calendar: Calendar = .current) -> Bool {
        let month = calendar.component(.month, from: date)
        return region.map(southern.contains) == true ? (6...8).contains(month) : month == 12 || month <= 2
    }

    /// The stored set, and back.
    static func decode(_ stored: String) -> Set<String> {
        Set(stored.split(separator: ",").map(String.init))
    }

    static func encode(_ open: Set<String>) -> String {
        open.sorted().joined(separator: ",")
    }

    /// What opens a locked thing or look, for its tile.
    static func condition(_ accessory: CreatureAccessory) -> String { condition(requirement(accessory)) }

    static func condition(_ requirement: Requirement) -> String {
        switch requirement {
        case .open: ""
        case .goalOrDays: String(localized: "ten.look.aquarium.lock")
        case .streak(7): String(localized: "assistant.wardrobe.lock.streak7")
        case .streak(30): String(localized: "assistant.wardrobe.lock.streak30")
        case .streak: String(localized: "assistant.wardrobe.lock.streak100")
        case .records(5): String(localized: "assistant.wardrobe.lock.records5")
        case .records: String(localized: "assistant.wardrobe.lock.records50")
        case .questions: String(localized: "assistant.wardrobe.lock.questions10")
        case .firstBudget: String(localized: "assistant.wardrobe.lock.firstBudget")
        case .budgetMonth: String(localized: "assistant.wardrobe.lock.budgetMonth")
        case .winter: String(localized: "assistant.wardrobe.lock.winter")
        case .firstGoal: String(localized: "assistant.wardrobe.lock.firstGoal")
        case .goalReached: String(localized: "assistant.wardrobe.lock.goalReached")
        case .nauryz: String(localized: "assistant.wardrobe.lock.nauryz")
        }
    }

    /// What Ten wears at `date`, one thing in each place, in the order it is drawn: the choice,
    /// the crown over it on a day Ten celebrated, a holiday's thing over both.
    static func outfit(choice: String, crownDay: String, at date: Date, calendar: Calendar = .current) -> [CreatureAccessory] {
        var things = chosen(choice)
        if crownDay == AssistantChatter.dayKey(date, calendar: calendar) { things.append(.crown) }
        if let holiday = holiday(at: date, calendar: calendar) { things.append(holiday) }
        return CreatureAccessory.outfit(things)
    }

    /// The stored choice as things, one for each place; a name this version does not know is left out.
    static func chosen(_ choice: String) -> [CreatureAccessory] {
        CreatureAccessory.outfit(choice.split(separator: ",").compactMap { CreatureAccessory(rawValue: String($0)) })
    }

    static func encode(_ outfit: [CreatureAccessory]) -> String {
        outfit.map(\.rawValue).joined(separator: ",")
    }

    /// The holiday's accessory, if `date` is one.
    static func holiday(at date: Date, calendar: Calendar = .current) -> CreatureAccessory? {
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        if (month == 12 && day == 31) || (month == 1 && day <= 2) { return .partyHat }
        if month == 3 && (21...23).contains(day) { return .taqiya }
        return nil
    }

    /// The accessory's name; "Nothing" for none.
    static func name(_ accessory: CreatureAccessory?) -> String {
        guard let accessory else { return String(localized: "assistant.wardrobe.none") }
        guard let key = entry(accessory)?.nameKey else { return "" }
        let value = String.LocalizationValue(key)
        return String(localized: value)
    }

    /// What opened, in Ten's moment: what he has on, then, of two for one place, the one that waits
    /// in the wardrobe ("Bow tie and Cape. Also in the wardrobe: Scarf"). One alone says what it was
    /// for ("Bow tie · 5 records"), where that reads as something done.
    static func announcement(_ things: [CreatureAccessory]) -> String {
        if things.count == 1, let thing = things.first {
            switch requirement(thing) {
            case .streak, .records, .questions, .budgetMonth: return "\(name(thing)) · \(condition(thing))"
            default: return name(thing)
            }
        }
        let worn = CreatureAccessory.outfit(things)
        let shown = things.filter(worn.contains).map { name($0) }.formatted(.list(type: .and))
        let waiting = things.filter { !worn.contains($0) }.map { name($0) }
        guard !waiting.isEmpty else { return shown }
        return shown + "\n" + String(format: String(localized: "moment.wardrobe.more"), waiting.formatted(.list(type: .and)))
    }

    /// A place's name, for the wardrobe's tabs.
    static func name(_ place: CreatureAccessory.Place) -> String {
        switch place {
        case .head: String(localized: "assistant.wardrobe.place.head")
        case .face: String(localized: "assistant.wardrobe.place.face")
        case .neck: String(localized: "assistant.wardrobe.place.neck")
        case .back: String(localized: "assistant.wardrobe.place.back")
        case .beside: String(localized: "assistant.wardrobe.place.beside")
        }
    }

    // MARK: - Looks

    /// The looks, in the order of their cards.
    static let looks: [CreatureBody] = [.drop, .slime, .spark, .aquarium]
    /// How a look is kept among what opened (`unlockedKey`, the seen ones too).
    static func storedName(_ look: CreatureBody) -> String { "look.\(look.rawValue)" }

    static func requirement(_ look: CreatureBody) -> Requirement {
        switch look {
        case .aquarium: .goalOrDays(7)
        case .drop, .slime, .spark, .particles: .open
        }
    }

    /// The looks open now, given what was opened before, by their stored names.
    static func openLooks(remembered: Set<String>, earned: Earned) -> Set<String> {
        Set(looks.filter {
            remembered.contains(storedName($0))
                || isMet(requirement($0), earned: earned, at: .distantPast, calendar: .current, region: nil)
        }.map(storedName))
    }

    static func name(_ look: CreatureBody) -> String {
        switch look {
        case .drop, .particles: String(localized: "ten.look.drop")
        case .slime: String(localized: "ten.look.slime")
        case .aquarium: String(localized: "ten.look.aquarium")
        case .spark: String(localized: "ten.look.spark")
        }
    }

    /// What Ten is like in a look, in a line.
    static func about(_ look: CreatureBody) -> String {
        switch look {
        case .drop, .particles: String(localized: "ten.look.drop.about")
        case .slime: String(localized: "ten.look.slime.about")
        case .aquarium: String(localized: "ten.look.aquarium.about")
        case .spark: String(localized: "ten.look.spark.about")
        }
    }
}
