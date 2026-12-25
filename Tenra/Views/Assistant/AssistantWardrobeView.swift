//
//  AssistantWardrobeView.swift
//  Tenra
//
//  Ten's wardrobe screen. The catalogue and its rules are AssistantWardrobe, the state
//  (what is worn, what is open, the record streak) TenWardrobeStore, both in Services/Agent.
//

import SwiftUI

/// Ten's wardrobe, from the assistant's home (the owner's review on a device): Ten in its look and in
/// everything the person chose, trying on the thing in the middle of DesignKit's PickerCarousel
/// (4.14.0) under it, saying a word about it; the looks and the places it is dressed in (the head, the
/// face, the neck, behind, beside) as chips, and the looks or the things of the one picked as cards. An
/// open one is worn once the cards settle on it, a locked one is only tried on, and what opened since
/// the last visit is named, its chips marked. The cards are all one size (Ten, still, in that look or
/// in that thing alone, with room for a two-line name, a lock when closed).
struct AssistantWardrobeView: View {
    @Environment(AppCoordinator.self) private var coordinator

    var body: some View {
        WardrobePicker(wardrobe: coordinator.tenWardrobe)
            .background(AppColors.Background.baseAlt)
            .navigationTitle(String(localized: "assistant.wardrobe.title"))
            .navigationBarTitleDisplayMode(.inline)
            .task {
                UsageEvents.shared.reach(.firstScreen(.wardrobe))
                await coordinator.refreshTenWardrobe()
            }
    }

    /// What opens a locked accessory, and where there is something to count, how far it is
    /// ("7 days in a row with a record · 4 of 7").
    static func condition(_ accessory: CreatureAccessory, progress: (done: Int, of: Int)?) -> String {
        condition(AssistantWardrobe.condition(accessory), progress: progress)
    }

    static func condition(_ condition: String, progress: (done: Int, of: Int)?) -> String {
        guard let progress else { return condition }
        let count = String(format: String(localized: "assistant.wardrobe.progress"), progress.done, progress.of)
        return "\(condition) · \(count)"
    }
}

/// The wardrobe itself, apart from the screen's loading, for the mockups.
struct WardrobePicker: View {
    /// What the chips offer.
    enum Shelf: Hashable {
        /// Ten's looks.
        case looks
        /// The things of one place.
        case place(CreatureAccessory.Place)

        static let all: [Shelf] = [.looks] + AssistantWardrobe.places.map { Shelf.place($0) }

        var name: String {
            switch self {
            case .looks: String(localized: "ten.look.place")
            case .place(let place): AssistantWardrobe.name(place)
            }
        }
    }

    /// A card of the carousel: a look, a thing, or nothing in a place.
    enum Option: Identifiable, Hashable {
        case look(CreatureBody)
        case thing(CreatureAccessory)
        case nothing

        var id: String {
            switch self {
            case .look(let look): AssistantWardrobe.storedName(look)
            case .thing(let accessory): accessory.rawValue
            case .nothing: "none"
            }
        }

        var name: String {
            switch self {
            case .look(let look): AssistantWardrobe.name(look)
            case .thing(let accessory): AssistantWardrobe.name(accessory)
            case .nothing: AssistantWardrobe.name(CreatureAccessory?.none)
            }
        }
    }

    let wardrobe: TenWardrobeStore

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// What was new when this visit began, or opened during it: named and marked till the screen
    /// is left.
    @State private var news: [CreatureAccessory]
    @State private var newLooks: [CreatureBody]
    @State private var shelf: Shelf
    /// The card in the middle of the carousel, by its id; it starts on what Ten wears there.
    @State private var focused: String?
    // Ten's word about what it tries on.
    @AppStorage(AssistantChatter.enabledKey) private var chatterOn = true
    @State private var speech: CreatureSpeech?
    @State private var gesture: CreatureGesture = .wave
    @State private var gestureCount = 0
    @State private var turn = 0
    /// The card Ten last spoke about, so opening a row says nothing.
    @State private var spokenOf: String?

    /// Opens on what is new, else on the looks.
    /// - Parameter tryingOn: The card to open on, for the mockups; else what is worn there.
    init(wardrobe: TenWardrobeStore, shelf givenShelf: Shelf? = nil, tryingOn: Option? = nil) {
        self.wardrobe = wardrobe
        _news = State(initialValue: wardrobe.unseen)
        _newLooks = State(initialValue: wardrobe.unseenLooks)
        var shelf = givenShelf ?? .looks
        if givenShelf == nil, wardrobe.unseenLooks.isEmpty, let thing = wardrobe.unseen.first { shelf = .place(thing.place) }
        _shelf = State(initialValue: shelf)
        let card = tryingOn ?? Self.worn(on: shelf, wardrobe)
        _focused = State(initialValue: card.id)
        _spokenOf = State(initialValue: card.id)
    }

    /// The card of what Ten wears on a shelf.
    private static func worn(on shelf: Shelf, _ wardrobe: TenWardrobeStore) -> Option {
        switch shelf {
        case .looks: .look(wardrobe.look)
        case .place(let place): wardrobe.chosen(in: place).map { Option.thing($0) } ?? .nothing
        }
    }

    private var worn: Option { Self.worn(on: shelf, wardrobe) }

    private var options: [Option] {
        switch shelf {
        case .looks: AssistantWardrobe.looks.map { Option.look($0) }
        case .place(let place): [Option.nothing] + AssistantWardrobe.things(in: place).map { Option.thing($0) }
        }
    }

    private var tryingOn: Option { options.first { $0.id == focused } ?? worn }

    /// The chip picked, its row opening on what is worn there. A tap on the picked one changes nothing.
    private var shownShelf: Binding<Shelf?> {
        Binding {
            shelf
        } set: { new in
            guard let new, new != shelf else { return }
            // Picked a moment ago, not yet worn (the cards wait to settle).
            leaveShelf()
            shelf = new
            let card = Self.worn(on: new, wardrobe).id
            focused = card
            spokenOf = card
        }
    }

    /// Ten's look, or the one tried on.
    private var look: CreatureBody {
        if case .look(let look) = tryingOn { look } else { wardrobe.look }
    }

    /// Everything Ten wears, with what is tried on in this place.
    private var outfit: [CreatureAccessory] {
        guard case .place(let place) = shelf else { return CreatureAccessory.outfit(wardrobe.chosen) }
        var things = wardrobe.chosen.filter { $0.place != place }
        if case .thing(let accessory) = tryingOn { things.append(accessory) }
        return CreatureAccessory.outfit(things)
    }

    private func isNew(_ shelf: Shelf) -> Bool {
        switch shelf {
        case .looks: !newLooks.isEmpty
        case .place(let place): news.contains { $0.place == place }
        }
    }

    private func isNew(_ option: Option) -> Bool {
        switch option {
        case .look(let look): newLooks.contains(look)
        case .thing(let accessory): news.contains(accessory)
        case .nothing: false
        }
    }

    /// Glad in its things; among the looks in the look's own colours, as on its card.
    private var previewMood: ParticleCreature.Mood {
        if outfit.contains(.sleepMask) { return .asleep }
        return shelf == .looks ? .idle : .happy
    }

    private var newsNames: [String] {
        newLooks.map { AssistantWardrobe.name($0) } + news.map { AssistantWardrobe.name($0) }
    }

    private func condition(_ option: Option) -> String? {
        switch option {
        case .look(let look) where !wardrobe.isOpen(look):
            AssistantWardrobeView.condition(AssistantWardrobe.condition(AssistantWardrobe.requirement(look)),
                                            progress: wardrobe.progress(look))
        case .thing(let accessory) where !wardrobe.isOpen(accessory):
            AssistantWardrobeView.condition(accessory, progress: wardrobe.progress(accessory))
        default:
            nil
        }
    }

    /// Under the cards: where the look shows, how the piggy bank lives, when things open.
    private var footer: String {
        switch tryingOn {
        case .look:
            String(localized: "ten.look.footer")
        case .thing(let accessory) where AssistantWardrobe.entry(accessory)?.companion != nil && !voiceOver:
            // VoiceOver does not reach the piggy, so it is not told to pet it.
            String(localized: "ten.piggy.hint")
        default:
            String(localized: "assistant.wardrobe.footer")
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.lg) {
                ParticleCreature(mood: previewMood, isInteractive: true,
                                 speech: chatterOn ? speech : nil, accessories: outfit)
                    .creatureGesture(gesture, trigger: gestureCount)
                    .creatureBody(look)
                    .onCreatureEvent { react(to: $0) }
                    .frame(width: WardrobeMetrics.preview, height: WardrobeMetrics.preview)
                    // Room over Ten for its words.
                    .padding(.top, AssistantMetrics.speechRoom)
                    .frame(maxWidth: .infinity)

                ChipPicker(options: Shelf.all, selection: shownShelf, inset: AppSpacing.lg) { shelf in
                    shelf.name + (isNew(shelf) ? " •" : "")
                }

                if !newsNames.isEmpty {
                    Text(String(format: String(localized: "assistant.wardrobe.news"),
                                newsNames.formatted(.list(type: .and))))
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.action)
                        .multilineTextAlignment(.center)
                        .screenPadding()
                }

                PickerCarousel(
                    items: options,
                    focused: $focused,
                    chosen: worn.id,
                    title: { $0.name + (isNew($0) ? " •" : "") },
                    condition: { condition($0) },
                    about: { if case .look(let look) = $0 { AssistantWardrobe.about(look) } else { nil } },
                    lockedLabel: String(localized: "assistant.wardrobe.locked")
                ) { option in
                    switch option {
                    case .look(let look):
                        ParticleCreature(mood: .idle).creatureBody(look)
                    case .thing(let accessory):
                        ParticleCreature(mood: accessory == .sleepMask ? .asleep : .idle, accessory: accessory)
                    case .nothing:
                        ParticleCreature(mood: .idle)
                    }
                }
                // A row of its own for each shelf: it opens on what is worn there.
                .id(shelf)

                Text(footer)
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, AppSpacing.lg)
            }
            .padding(.vertical, AppSpacing.lg)
        }
        // "Wear it" in a moment over the wardrobe puts a thing on past the cards.
        .onChange(of: worn) { _, card in
            focused = card.id
        }
        .onChange(of: focused) { _, _ in HapticManager.selection() }
        // Not on every card that passes the middle: on the way to a locked one Ten would end up in
        // the last open one it passed.
        .task(id: focused) {
            try? await Task.sleep(for: WardrobeMetrics.settle)
            guard !Task.isCancelled else { return }
            wear()
            present()
        }
        .onChange(of: wardrobe.unseen) { _, unseen in
            news = AssistantWardrobe.things.filter { news.contains($0) || unseen.contains($0) }
        }
        .onChange(of: wardrobe.unseenLooks) { _, unseen in
            newLooks = AssistantWardrobe.looks.filter { newLooks.contains($0) || unseen.contains($0) }
        }
        .onDisappear(perform: leaveShelf)
    }

    /// What the cards stopped at is worn, and what is new on this shelf was seen.
    private func leaveShelf() {
        wear()
        switch shelf {
        case .looks: wardrobe.markLooksSeen()
        case .place(let place): wardrobe.markSeen(in: place)
        }
    }

    /// Puts on what the cards stopped at; a locked one is only tried on (TenWardrobeStore.choose).
    private func wear() {
        guard let focused, let option = options.first(where: { $0.id == focused }) else { return }
        switch (option, shelf) {
        case (.look(let look), _): wardrobe.choose(look)
        case (.thing(let accessory), .place(let place)): wardrobe.choose(accessory, for: place)
        case (.nothing, .place(let place)): wardrobe.choose(nil, for: place)
        default: break
        }
    }

    // MARK: - Ten's words

    /// Ten introduces itself in the look, or says its word about the thing, once for each card.
    private func present() {
        guard spokenOf != focused else { return }
        spokenOf = focused
        switch tryingOn {
        case .look(let look): say(TenCharacter.of(look).hello[0])
        case .thing(let accessory): AssistantWardrobe.line(accessory, in: look).map(say)
        case .nothing: speech = nil
        }
    }

    private func say(_ line: TenLine) {
        turn += 1
        let sleeps = outfit.contains(.sleepMask)
        speech = CreatureSpeech(line.text, emotion: sleeps ? .whisper : .joy, id: "wardrobe-\(turn)")
        // Asleep in its mask it only murmurs.
        if !sleeps, let next = line.gesture {
            gesture = next
            gestureCount += 1
        }
    }

    /// A touch in the wardrobe is answered as on Ten's home.
    private func react(to event: CreatureEvent) {
        switch event {
        case .tapped:
            say(AssistantChatter.line(turn, of: AssistantChatter.tapLines(look: look, wearing: outfit)))
        case .petted(let thing):
            guard let lines = AssistantWardrobe.entry(thing)?.companion?.petted else { return }
            say(AssistantChatter.line(turn, of: lines))
        case .sneezed(let thing):
            guard let lines = AssistantWardrobe.entry(thing)?.companion?.sneezed else { return }
            say(AssistantChatter.line(turn, of: lines))
        case .caughtCoin:
            break
        }
    }
}

private enum WardrobeMetrics {
    /// Ten trying on, above the carousel.
    static let preview: CGFloat = 200
    /// How long the cards rest before what they stopped at is worn.
    static let settle: Duration = .milliseconds(350)
}

#Preview {
    NavigationStack {
        AssistantWardrobeView()
    }
}
