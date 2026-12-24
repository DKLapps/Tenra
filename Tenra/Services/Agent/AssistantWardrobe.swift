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

import SwiftUI

enum AssistantWardrobe {
    /// The person's choice: raw values of `CreatureAccessory` joined by commas, one for each place
    /// (one alone until 1.14), empty for nothing.
    static let choiceKey = "assistant.accessory"
    /// The day Ten last celebrated with the person, `yyyy-MM-dd` (AssistantChatter.dayKey).
    static let crownDayKey = "assistant.crownDay"
    /// The accessories already opened, their raw values joined by commas.
    static let unlockedKey = "assistant.wardrobe.unlocked"

    /// The places, in the order of the wardrobe's tabs.
    static let places: [CreatureAccessory.Place] = [.head, .face, .neck, .back, .beside]

    /// What the wardrobe offers, in the order of its cards. A list of its own, not DesignKit's
    /// `allCases`: a thing DesignKit adds joins the wardrobe with its name, its condition and its
    /// strings.
    static let things: [CreatureAccessory] = [
        .headphones, .beanie, .partyHat, .scholarCap, .topHat, .crown, .taqiya,
        .glasses, .sunglasses, .sleepMask, .starGlasses,
        .scarf, .bowTie,
        .cape,
        .piggyBank,
    ]

    static func things(in place: CreatureAccessory.Place) -> [CreatureAccessory] {
        things.filter { $0.place == place }
    }

    /// What opens an accessory.
    enum Requirement: Equatable {
        case open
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

    static func requirement(_ accessory: CreatureAccessory) -> Requirement {
        switch accessory {
        case .glasses, .headphones, .beanie: .open
        case .scarf: .winter
        case .bowTie: .records(5)
        case .cape: .records(50)
        case .piggyBank: .firstBudget
        case .topHat: .budgetMonth
        case .scholarCap: .questions(10)
        case .sunglasses: .streak(7)
        case .sleepMask: .streak(30)
        case .starGlasses: .streak(100)
        case .partyHat: .firstGoal
        case .crown: .goalReached
        case .taqiya: .nauryz
        // Not among `things`: never offered, never open.
        default: .goalReached
        }
    }

    /// What the person has earned, as far as the wardrobe counts it. What a caller does not know
    /// it leaves false or 0: nothing closes for it.
    struct Earned: Equatable {
        var bestStreak = 0
        var records = 0
        var questions = 0
        var hasGoal = false
        var hasReachedGoal = false
        var hasBudget = false
        var hasBudgetMonth = false
    }

    /// What is open now, given what was opened before: newly met requirements join it.
    static func unlocked(remembered: Set<String>, earned: Earned, at date: Date, calendar: Calendar = .current,
                         region: String? = Locale.current.region?.identifier) -> Set<String> {
        var open = remembered
        for accessory in things {
            let met: Bool
            switch requirement(accessory) {
            case .open: met = true
            case .streak(let days): met = earned.bestStreak >= days
            case .records(let count): met = earned.records >= count
            case .questions(let count): met = earned.questions >= count
            case .firstGoal: met = earned.hasGoal
            case .goalReached: met = earned.hasReachedGoal
            case .firstBudget: met = earned.hasBudget
            case .budgetMonth: met = earned.hasBudgetMonth
            case .winter: met = isWinter(at: date, region: region, calendar: calendar)
            case .nauryz: met = holiday(at: date, calendar: calendar) == .taqiya
            }
            if met { open.insert(accessory.rawValue) }
        }
        return open
    }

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

    /// What opens a locked accessory, for its tile.
    static func condition(_ accessory: CreatureAccessory) -> String {
        switch requirement(accessory) {
        case .open: ""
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
        switch accessory {
        case .none: String(localized: "assistant.wardrobe.none")
        case .partyHat: String(localized: "assistant.wardrobe.partyHat")
        case .crown: String(localized: "assistant.wardrobe.crown")
        case .beanie: String(localized: "assistant.wardrobe.beanie")
        case .taqiya: String(localized: "assistant.wardrobe.taqiya")
        case .headphones: String(localized: "assistant.wardrobe.headphones")
        case .glasses: String(localized: "assistant.wardrobe.glasses")
        case .sunglasses: String(localized: "assistant.wardrobe.sunglasses")
        case .sleepMask: String(localized: "assistant.wardrobe.sleepMask")
        case .topHat: String(localized: "assistant.wardrobe.topHat")
        case .scholarCap: String(localized: "assistant.wardrobe.scholarCap")
        case .starGlasses: String(localized: "assistant.wardrobe.starGlasses")
        case .scarf: String(localized: "assistant.wardrobe.scarf")
        case .bowTie: String(localized: "assistant.wardrobe.bowTie")
        case .cape: String(localized: "assistant.wardrobe.cape")
        case .piggyBank: String(localized: "assistant.wardrobe.piggyBank")
        default: ""
        }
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
}
