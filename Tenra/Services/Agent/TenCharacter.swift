//
//  TenCharacter.swift
//  Tenra
//
//  Ten's four characters, one for each look (the owner's decision of 2026-12-25,
//  docs/decisions/2026-12-25-ten-looks-have-characters.md): what Ten says and does when it greets,
//  is tapped, thinks to itself or gets dizzy. The Drop is clear about everything and notices the
//  smallest speck; the Slime is kindness itself and never hurries; the Aquarium has its head in the
//  clouds and lives with a goldfish; the Spark cannot sit still. What Ten says about the person's
//  money (moments, replies, empty lists) is the same in every look.
//
//  A line is a key of Localizable.strings and what Ten does with it, a gesture only its body can
//  do. A new line: one more here and its key in every language (TenCharacterTests finds a missing
//  one). A line fits every look or belongs to one, never the other way round: nothing flows out of
//  a flame.
//

import SwiftUI

/// A line of Ten's and what Ten does while it says it.
struct TenLine: Equatable {
    /// Its key in Localizable.strings.
    let key: String
    var gesture: CreatureGesture?

    init(_ key: String, _ gesture: CreatureGesture? = nil) {
        self.key = key
        self.gesture = gesture
    }

    init(_ key: String, _ habit: CreatureHabit) {
        self.init(key, .habit(habit))
    }

    var text: String {
        let value = String.LocalizationValue(key)
        return String(localized: value)
    }
}

/// How Ten is in one look.
struct TenCharacter {
    /// In place of "Good morning!" now and then.
    let hello: [TenLine]
    /// Late at night, whispered.
    let night: TenLine
    /// Tapped.
    let taps: [TenLine]
    /// Three quick taps.
    let dizzy: TenLine
    /// What Ten thinks to itself on its home.
    let thoughts: [TenLine]
    /// The pictures it daydreams of, SF Symbols.
    let pictures: [String]

    /// Every line, for the tests.
    var lines: [TenLine] { hello + [night] + taps + [dizzy] + thoughts }

    static func of(_ look: CreatureBody) -> TenCharacter {
        switch look {
        case .drop, .particles: drop
        case .slime: slime
        case .aquarium: aquarium
        case .spark: spark
        }
    }

    private static let drop = TenCharacter(
        hello: [TenLine("ten.drop.hello.1", .wave), TenLine("ten.drop.hello.2", .ripple)],
        night: TenLine("ten.drop.night"),
        taps: [TenLine("ten.drop.tap.1", .ripple), TenLine("ten.drop.tap.2", .ripple), TenLine("ten.drop.tap.3", .speck)],
        dizzy: TenLine("ten.drop.dizzy"),
        thoughts: [TenLine("ten.drop.thought.1"), TenLine("ten.drop.thought.2"), TenLine("ten.drop.thought.3")],
        pictures: ["drop.fill", "eye.fill"]
    )

    private static let slime = TenCharacter(
        hello: [TenLine("ten.slime.hello.1", .hop), TenLine("ten.slime.hello.2", .wave)],
        night: TenLine("ten.slime.night"),
        taps: [TenLine("ten.slime.tap.1", .jiggle), TenLine("ten.slime.tap.2", .jiggle), TenLine("ten.slime.tap.3", .bounce)],
        dizzy: TenLine("ten.slime.dizzy"),
        thoughts: [TenLine("ten.slime.thought.1"), TenLine("ten.slime.thought.2"), TenLine("ten.slime.thought.3")],
        pictures: ["heart.fill", "bed.double.fill"]
    )

    private static let aquarium = TenCharacter(
        hello: [TenLine("ten.aquarium.hello.1", .wave), TenLine("ten.aquarium.hello.2", .followFish)],
        night: TenLine("ten.aquarium.night"),
        taps: [TenLine("ten.aquarium.tap.1", .bubble), TenLine("ten.aquarium.tap.2", .followFish), TenLine("ten.aquarium.tap.3", .rock)],
        dizzy: TenLine("ten.aquarium.dizzy"),
        thoughts: [TenLine("ten.aquarium.thought.1"), TenLine("ten.aquarium.thought.2"), TenLine("ten.aquarium.thought.3")],
        pictures: ["fish.fill", "water.waves"]
    )

    private static let spark = TenCharacter(
        hello: [TenLine("ten.spark.hello.1", .flicker), TenLine("ten.spark.hello.2", .dart)],
        night: TenLine("ten.spark.night"),
        taps: [TenLine("ten.spark.tap.1", .flare), TenLine("ten.spark.tap.2", .flicker), TenLine("ten.spark.tap.3", .dart)],
        dizzy: TenLine("ten.spark.dizzy"),
        thoughts: [TenLine("ten.spark.thought.1"), TenLine("ten.spark.thought.2"), TenLine("ten.spark.thought.3")],
        pictures: ["flame.fill", "bolt.fill"]
    )
}

/// What Ten says about who is beside it (WardrobeThing.companion): the piggy bank.
struct TenCompanion {
    /// It was petted.
    let petted: [TenLine]
    let sneezed: [TenLine]
    /// It caught a coin: money was put towards a goal (TenSavings).
    let caughtCoin: [TenLine]

    var lines: [TenLine] { petted + sneezed + caughtCoin }

    static let piggy = TenCompanion(
        petted: [TenLine("ten.piggy.pet.1"), TenLine("ten.piggy.pet.2"), TenLine("ten.piggy.pet.3")],
        sneezed: [TenLine("ten.piggy.sneeze.1"), TenLine("ten.piggy.sneeze.2")],
        caughtCoin: [TenLine("ten.piggy.coin.1"), TenLine("ten.piggy.coin.2")]
    )
}
