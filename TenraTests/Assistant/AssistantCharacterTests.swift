//
//  AssistantCharacterTests.swift
//  TenraTests
//
//  Ten as a character: what opens its accessories, what it says and does in each look and in each
//  thing, what it daydreams of, the coin for the piggy bank. The record streak and the wardrobe's
//  state: TenWardrobeStoreTests.
//

import Testing
import Foundation
@testable import Tenra

@Suite("Ten as a character")
struct AssistantCharacterTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    // MARK: Wardrobe

    @Test("Three accessories are open from the start")
    func openFromStart() {
        let open = AssistantWardrobe.unlocked(remembered: [], earned: .init(bestStreak: 1),
                                              at: day(2026, 10, 15), calendar: calendar, region: "KZ")
        #expect(open == ["glasses", "headphones", "beanie"])
    }

    @Test("Streaks, goals and Nauryz open the rest")
    func unlocks() {
        let week = AssistantWardrobe.unlocked(remembered: [], earned: .init(bestStreak: 7, hasGoal: true),
                                              at: day(2026, 10, 15), calendar: calendar, region: "KZ")
        #expect(week.contains("sunglasses"))
        #expect(week.contains("partyHat"))
        #expect(!week.contains("sleepMask"))
        #expect(!week.contains("crown"))
        let all = AssistantWardrobe.unlocked(
            remembered: ["scarf"],
            earned: .init(bestStreak: 100, records: 50, questions: 10, hasGoal: true, hasReachedGoal: true,
                          hasBudget: true, hasBudgetMonth: true),
            at: day(2026, 3, 22), calendar: calendar, region: "KZ"
        )
        #expect(all == Set(AssistantWardrobe.things.map(\.rawValue)))
    }

    @Test("Records, questions and budgets open their own things")
    func counted() {
        func opened(_ earned: AssistantWardrobe.Earned) -> Set<String> {
            AssistantWardrobe.unlocked(remembered: [], earned: earned, at: day(2026, 10, 15), calendar: calendar, region: "KZ")
                .subtracting(["glasses", "headphones", "beanie"])
        }
        #expect(opened(.init(records: 4)) == [])
        #expect(opened(.init(records: 5)) == ["bowTie"])
        #expect(opened(.init(records: 50)) == ["bowTie", "cape"])
        #expect(opened(.init(questions: 9)) == [])
        #expect(opened(.init(questions: 10)) == ["scholarCap"])
        #expect(opened(.init(hasBudget: true)) == ["piggyBank"])
        #expect(opened(.init(hasBudgetMonth: true)) == ["topHat"])
    }

    @Test("The scarf opens in winter, June to August in the south")
    func winter() {
        func scarf(_ date: Date, _ region: String?) -> Bool {
            AssistantWardrobe.unlocked(remembered: [], earned: .init(), at: date, calendar: calendar, region: region)
                .contains("scarf")
        }
        #expect(scarf(day(2026, 12, 24), "KZ"))
        #expect(scarf(day(2026, 2, 1), nil))
        #expect(!scarf(day(2026, 10, 15), "KZ"))
        #expect(!scarf(day(2026, 12, 24), "AU"))
        #expect(scarf(day(2026, 7, 1), "AU"))
    }

    @Test("Every thing the wardrobe offers has a name")
    func names() {
        for thing in AssistantWardrobe.things {
            #expect(!AssistantWardrobe.name(thing).isEmpty, "\(thing)")
            #expect(AssistantWardrobe.requirement(thing) == .open || !AssistantWardrobe.condition(thing).isEmpty, "\(thing)")
        }
        #expect(AssistantWardrobe.places.allSatisfy { !AssistantWardrobe.things(in: $0).isEmpty })
        #expect(Set(AssistantWardrobe.places) == Set(CreatureAccessory.Place.allCases))
        #expect(Set(AssistantWardrobe.things).count == AssistantWardrobe.things.count)
    }

    @Test("What was opened stays open")
    func remembered() {
        let open = AssistantWardrobe.unlocked(remembered: ["crown"], earned: .init(bestStreak: 1),
                                              at: day(2026, 10, 15), calendar: calendar, region: "KZ")
        #expect(open.contains("crown"))
        #expect(AssistantWardrobe.decode(AssistantWardrobe.encode(open)) == open)
    }

    @Test("A holiday, then the crown day, dress the head; the rest stays as chosen")
    func dressing() {
        func outfit(_ choice: String, crownDay: String = "", _ date: Date) -> [CreatureAccessory] {
            AssistantWardrobe.outfit(choice: choice, crownDay: crownDay, at: date, calendar: calendar)
        }
        let plain = day(2026, 10, 15)
        #expect(Set(outfit("beanie,scarf", day(2027, 1, 1))) == [.partyHat, .scarf])
        #expect(Set(outfit("glasses", day(2026, 3, 21))) == [.taqiya, .glasses])
        #expect(Set(outfit("beanie,glasses", crownDay: "2026-10-15", plain)) == [.crown, .glasses])
        #expect(outfit("", plain).isEmpty)
        // One thing alone, as stored before 1.13; a name this version does not know is left out.
        #expect(outfit("glasses", plain) == [.glasses])
        #expect(outfit("glasses,jetpack", plain) == [.glasses])
        // Two in one place: the later one.
        #expect(outfit("scarf,bowTie", plain) == [.bowTie])
    }

    // MARK: What Ten says

    /// Every line of the characters, of the things and of who is beside Ten.
    private var allLines: [TenLine] {
        var lines = AssistantWardrobe.looks.flatMap { TenCharacter.of($0).lines }
        for thing in AssistantWardrobe.catalogue {
            // No look of its own: the line for most of them.
            lines.append(thing.line(in: .particles))
            lines += thing.ownLines.map { thing.line(in: $0) }
            lines += thing.companion?.lines ?? []
        }
        return lines
    }

    @Test("Every line, look and thing has its words in every language")
    func words() throws {
        let keys = allLines.map(\.key) + AssistantWardrobe.catalogue.map(\.nameKey) + [
            "ten.look.place", "ten.look.footer", "ten.look.aquarium.lock", "ten.piggy.hint", "moment.look.title", "moment.look.wear",
        ] + AssistantWardrobe.looks.flatMap { ["ten.look.\($0.rawValue)", "ten.look.\($0.rawValue).about"] }
        #expect(Set(keys).count == keys.count)
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        #expect(languages.count >= 12)
        for language in languages {
            let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
            let bundle = try #require(Bundle(path: path))
            for key in keys {
                let text = bundle.localizedString(forKey: key, value: nil, table: nil)
                #expect(text != key && !text.isEmpty, "\(key) in \(language)")
                #expect(!text.contains("—"), "\(key) in \(language)")
            }
        }
    }

    @Test("A look says and does only what its body can; the looks share no line")
    func characters() {
        for look in AssistantWardrobe.looks {
            let character = TenCharacter.of(look)
            #expect(character.hello.count >= 2 && character.taps.count >= 3 && character.thoughts.count >= 3)
            for line in character.lines {
                if case .habit(let habit) = line.gesture { #expect(habit.body == nil || habit.body == look, "\(line.key)") }
            }
            #expect(!AssistantWardrobe.name(look).isEmpty && !AssistantWardrobe.about(look).isEmpty)
        }
        // A thing goes with every look.
        for thing in AssistantWardrobe.catalogue {
            if let habit = thing.accessory.habit { #expect(habit.body == nil, "\(thing.accessory)") }
        }
        // But a flame is not cold in a hat, and the Aquarium had company before the piggy.
        #expect(AssistantWardrobe.line(.beanie, in: .spark)?.key == "assistant.wardrobe.beanie.line.spark")
        #expect(AssistantWardrobe.line(.beanie, in: .slime)?.key == "assistant.wardrobe.beanie.line")
        #expect(AssistantWardrobe.line(.piggyBank, in: .aquarium)?.key == "assistant.wardrobe.piggyBank.line.aquarium")
    }

    @Test("The greeting takes turns by the day; late at night it is a whisper with no gesture")
    func greetings() {
        func hello(_ day: Int, hour: Int) -> TenLine {
            let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
            return AssistantChatter.greeting(at: date, look: .spark, calendar: calendar)
        }
        let week = (1...3).map { hello($0, hour: 9).key }
        #expect(Set(week) == ["assistant.chatter.morning", "ten.spark.hello.1", "ten.spark.hello.2"])
        #expect(hello(1, hour: 9) == hello(1, hour: 9))
        #expect(Set((1...2).map { hello($0, hour: 23).key }) == ["assistant.chatter.night", "ten.spark.night"])
        #expect(hello(1, hour: 23).gesture == nil && hello(2, hour: 23).gesture == nil)
    }

    @Test("Lines for taps: the look's, a plain one and those of what Ten wears, none twice in a row")
    func taps() {
        let lines = AssistantChatter.tapLines(look: .slime, wearing: [.topHat, .piggyBank])
        #expect(lines.prefix(3).map(\.key) == ["ten.slime.tap.1", "assistant.chatter.tickles", "assistant.wardrobe.topHat.line"])
        #expect(Set(lines.map(\.key)).count == lines.count)
        #expect(lines.count == 3 + 4 + 2)
        for turn in 0..<20 {
            #expect(AssistantChatter.line(turn, of: lines) != AssistantChatter.line(turn + 1, of: lines))
        }
        #expect(!AssistantChatter.tapLines(look: .drop, wearing: []).contains { $0.key.contains("slime") })
    }

    @Test("Thoughts start from another line each day")
    func thoughts() {
        let today = AssistantChatter.thoughts(look: .aquarium, at: day(2026, 10, 15), calendar: calendar)
        let tomorrow = AssistantChatter.thoughts(look: .aquarium, at: day(2026, 10, 16), calendar: calendar)
        #expect(Set(today) == Set(tomorrow))
        #expect(today.first != tomorrow.first)
    }

    // MARK: The coin

    @Test("Money put towards a goal is told once; a new goal, a smaller one or the first visit is not")
    func savings() {
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        #expect(!TenSavings.noteVisit(["a": 100], defaults: defaults))
        #expect(!TenSavings.noteVisit(["a": 100], defaults: defaults))
        #expect(TenSavings.noteVisit(["a": 150], defaults: defaults))
        #expect(!TenSavings.noteVisit(["a": 150], defaults: defaults))
        #expect(!TenSavings.noteVisit(["a": 150, "b": 70], defaults: defaults))
        #expect(!TenSavings.noteVisit(["a": 120, "b": 70], defaults: defaults))
        #expect(TenSavings.noteVisit(["a": 110, "b": 71], defaults: defaults))
    }

    // MARK: Daydreams

    @Test("What the look and the things bring comes before the neutral pictures")
    func daydreamsOfTheCharacter() {
        let pictures = AssistantDaydreams.pictures(look: .aquarium, wearing: [.headphones])
        #expect(pictures.first == "fish.fill")
        #expect(pictures.last == "music.note")
        let symbols = AssistantDaydreams.symbols(payments: [], goals: [], spendingRising: false, debtDueDates: [],
                                                 character: pictures, now: day(2026, 10, 15), exists: { $0 != "water.waves" })
        #expect(symbols == ["fish.fill", "music.note"] + AssistantDaydreams.neutral)
    }

    @Test("The person's own things come first, the neutral ones after")
    func daydreams() {
        let now = day(2026, 10, 15)
        let symbols = AssistantDaydreams.symbols(
            payments: [
                .init(icon: .sfSymbol("music.note"), date: now.addingTimeInterval(2 * 24 * 3600)),
                .init(icon: .sfSymbol("tv.fill"), date: now.addingTimeInterval(20 * 24 * 3600)),
            ],
            goals: [
                .init(icon: .sfSymbol("car.fill"), progress: 0.8, reachedAt: nil),
                .init(icon: nil, progress: 0.2, reachedAt: nil),
            ],
            spendingRising: true,
            debtDueDates: [now.addingTimeInterval(3 * 24 * 3600)],
            now: now,
            exists: { _ in true }
        )
        #expect(symbols == ["music.note", "car.fill", "chart.line.uptrend.xyaxis", "handshake.fill",
                            "cup.and.saucer.fill", "star.fill", "airplane"])
    }

    @Test("A brand logo is a card, a goal reached this week a trophy, a missing symbol its fallback")
    func daydreamFallbacks() {
        let now = day(2026, 10, 15)
        let symbols = AssistantDaydreams.symbols(
            payments: [.init(icon: .brandService("netflix"), date: now.addingTimeInterval(3600))],
            goals: [.init(icon: .sfSymbol("car.fill"), progress: 1, reachedAt: now.addingTimeInterval(-2 * 24 * 3600))],
            spendingRising: false,
            debtDueDates: [now.addingTimeInterval(-24 * 3600)],
            now: now,
            exists: { $0 != "handshake.fill" }
        )
        #expect(symbols == ["creditcard.fill", "trophy.fill", "banknote.fill", "cup.and.saucer.fill", "star.fill", "airplane"])
    }

    @Test("Nothing on its mind: the neutral pictures only")
    func daydreamsNeutral() {
        let symbols = AssistantDaydreams.symbols(payments: [], goals: [], spendingRising: false, debtDueDates: [],
                                                 now: day(2026, 10, 15), exists: { _ in true })
        #expect(symbols == AssistantDaydreams.neutral)
    }
}
