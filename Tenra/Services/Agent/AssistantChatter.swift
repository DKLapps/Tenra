//
//  AssistantChatter.swift
//  Tenra
//
//  What Ten says and does around the conversation (DesignKit 4.10, the owner's list): a greeting
//  once a day on the assistant's home (morning, afternoon, evening, a whisper late at night), a
//  hint pointing at the ready-made questions while there are no chats, a thought while it works,
//  a cheer for a celebrated reply, a word for a proud, a kind or a worrying one, a word when
//  something goes wrong, and a line now and then when it is tapped. Half of what Ten says for its
//  own sake is in the character of its look (TenCharacter) or about what it wears
//  (WardrobeThing), and comes with a movement of that look's. "Ten chats" in Settings turns the
//  lines off; the gestures stay. The details of an error stay in the thread: the words are only
//  Ten's reaction. Each line's emotion sets how its letters move (joy hops, a thought sways, worry
//  trembles); unset, it follows the mood.
//

import SwiftUI

enum AssistantChatter {
    /// "Ten chats" (Settings › Assistant Ten), on by default.
    static let enabledKey = "assistant.chatter"
    /// The day Ten last greeted, `yyyy-MM-dd`.
    static let greetedDayKey = "assistant.greetedDay"
    /// How long Ten works before a thought appears.
    static let thoughtDelay: Duration = .seconds(1.5)
    /// The shortest gap between two lines for taps, and the window three taps make Ten dizzy in
    /// (as ParticleCreature's own dizzy reaction).
    static let tapLineGap: TimeInterval = 2
    static let dizzyWindow: TimeInterval = 2
    /// How long after a line Ten says one nobody asked for (the piggy sneezed).
    static let quietGap: TimeInterval = 5

    /// A day as `yyyy-MM-dd` in the person's calendar.
    nonisolated static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Late at night (23:00 to 05:00): Ten whispers and, at rest, looks sleepy.
    static func isLate(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 23 || hour < 5
    }

    /// The day's greeting: the hour's words or, on two days of three, the look's own, glad, with
    /// their gesture. Late at night a whisper, the plain one and the look's by turns.
    static func greeting(at date: Date, look: CreatureBody, calendar: Calendar = .current) -> TenLine {
        let character = TenCharacter.of(look)
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        let plain: String
        switch calendar.component(.hour, from: date) {
        case 5..<12: plain = "assistant.chatter.morning"
        case 12..<18: plain = "assistant.chatter.afternoon"
        case 18..<23: plain = "assistant.chatter.evening"
        default: return line(day, of: [TenLine("assistant.chatter.night"), character.night])
        }
        return line(day, of: [TenLine(plain, .wave)] + character.hello)
    }

    /// Ten's line as it is said: glad, or a whisper late at night.
    static func speech(greeting line: TenLine, at date: Date, calendar: Calendar = .current) -> CreatureSpeech {
        CreatureSpeech(line.text, emotion: isLate(date, calendar: calendar) ? .whisper : .joy)
    }

    /// One of `lines` by turns.
    static func line(_ turn: Int, of lines: [TenLine]) -> TenLine {
        lines[((turn % lines.count) + lines.count) % lines.count]
    }

    /// While there are no chats: a hint at the ready-made questions under Ten.
    static var askMe: CreatureSpeech {
        CreatureSpeech(String(localized: "assistant.chatter.askMe"))
    }

    /// The thought while Ten works, taking turns: words, and every other time a picture drawn
    /// in dots of light (DesignKit 4.11), read by VoiceOver as the words it stands for.
    static func thought(_ turn: Int) -> CreatureSpeech {
        let lines = [
            String(localized: "assistant.chatter.hmm"),
            String(localized: "assistant.chatter.counting"),
            String(localized: "assistant.chatter.looking"),
        ]
        if turn % 2 == 1 {
            let pictures = [
                ("chart.bar.fill", String(localized: "assistant.chatter.counting")),
                ("magnifyingglass", String(localized: "assistant.chatter.looking")),
                ("creditcard.fill", String(localized: "assistant.chatter.counting")),
            ]
            let picture = pictures[(turn / 2) % pictures.count]
            return CreatureSpeech(symbol: picture.0, label: picture.1, placement: .trailing,
                                  duration: .untilChanged, id: turn)
        }
        return CreatureSpeech(lines[(turn / 2) % lines.count], emotion: .thought, placement: .trailing,
                              maxWidth: AssistantMetrics.chatSpeechWidth, duration: .untilChanged, id: turn)
    }

    /// A celebrated reply.
    static var cheer: CreatureSpeech {
        CreatureSpeech(String(localized: "assistant.chatter.yay"), emotion: .joy, placement: .trailing,
                       maxWidth: AssistantMetrics.chatSpeechWidth)
    }

    /// A reply about progress the person made (a budget kept, money put towards a goal).
    static var wellDone: CreatureSpeech {
        CreatureSpeech(String(localized: "assistant.chatter.wellDone"), emotion: .joy, placement: .trailing,
                       maxWidth: AssistantMetrics.chatSpeechWidth)
    }

    /// The person thanked Ten.
    static var aww: CreatureSpeech {
        CreatureSpeech(String(localized: "assistant.chatter.aww"), emotion: .joy, placement: .trailing,
                       maxWidth: AssistantMetrics.chatSpeechWidth)
    }

    /// A worrying reply (overspending, a debt overdue, a goal behind): a word of sympathy.
    static var sympathy: CreatureSpeech {
        CreatureSpeech(String(localized: "assistant.chatter.sympathy"), emotion: .sad, placement: .trailing,
                       maxWidth: AssistantMetrics.chatSpeechWidth)
    }

    /// Ten's reaction to a question that was not answered, and its gesture; `nil` for the
    /// failures the thread explains on its own (limits, Pro, the region).
    static func reaction(to failure: AssistantFailure) -> (CreatureSpeech?, CreatureGesture) {
        switch failure {
        case .offline:
            return (CreatureSpeech(String(localized: "assistant.chatter.offline"), emotion: .worry,
                                   placement: .trailing, maxWidth: AssistantMetrics.chatSpeechWidth), .flinch)
        case .refused, .generic:
            return (CreatureSpeech(String(localized: "assistant.chatter.unclear"), emotion: .calm, placement: .trailing,
                                   maxWidth: AssistantMetrics.chatSpeechWidth), .shrug)
        case .busy, .limitReached, .proRequired, .regionUnavailable, .unavailable, .freeLimit,
             .unsupportedDevice, .tooLong:
            return (nil, .flinch)
        }
    }

    /// What Ten may say to a tap: a line of its look, one any look says and one of a thing it wears,
    /// by turns, so the same one never comes twice in a row.
    static func tapLines(look: CreatureBody, wearing things: [CreatureAccessory]) -> [TenLine] {
        let own = TenCharacter.of(look).taps
        let plain = ["tickles", "here", "help", "hehe"].map { TenLine("assistant.chatter.\($0)") }
        let worn = things.compactMap { AssistantWardrobe.line($0, in: look) }
        return (0..<max(own.count, plain.count, worn.count)).flatMap { k in
            [own, plain, worn].compactMap { k < $0.count ? $0[k] : nil }
        }
    }

    /// Three quick taps: the look's word for it and the plain one by turns.
    static func dizzy(_ turn: Int, look: CreatureBody) -> CreatureSpeech {
        let said = line(turn, of: [TenCharacter.of(look).dizzy, TenLine("assistant.chatter.dizzy")])
        return CreatureSpeech(said.text, emotion: .dizzy, id: "dizzy-\(turn)")
    }

    /// What Ten thinks to itself, starting from another line each day.
    static func thoughts(look: CreatureBody, at date: Date, calendar: Calendar = .current) -> [String] {
        let lines = TenCharacter.of(look).thoughts
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        return lines.indices.map { line(day + $0, of: lines).text }
    }
}
