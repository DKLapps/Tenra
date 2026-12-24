//
//  AssistantWardrobeView.swift
//  Tenra
//
//  Ten's wardrobe screen. The catalogue and its rules are AssistantWardrobe, the state
//  (what is worn, what is open, the record streak) TenWardrobeStore, both in Services/Agent.
//

import SwiftUI

/// Ten's wardrobe, from the assistant's home (the owner's review on a device): Ten in everything
/// the person chose, trying on the thing in the middle of DesignKit's PickerCarousel (4.14.0) under
/// it; the places it is dressed in (the head, the face, the neck, behind, beside) as tabs, and the
/// things of the one picked as cards. Scrolling puts an open thing on at once and only tries a
/// locked one on. The cards are all one size (Ten, still, in that thing alone, with room for a
/// two-line name, a lock when closed).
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
                // What is open now has been shown: the hanger's dot goes.
                coordinator.tenWardrobe.markSeen()
            }
    }

    /// What opens a locked accessory, and where there is something to count, how far it is
    /// ("7 days in a row with a record · 4 of 7").
    static func condition(_ accessory: CreatureAccessory, progress: (done: Int, of: Int)?) -> String {
        let condition = AssistantWardrobe.condition(accessory)
        guard let progress else { return condition }
        let count = String(format: String(localized: "assistant.wardrobe.progress"), progress.done, progress.of)
        return "\(condition) · \(count)"
    }
}

/// The wardrobe itself, apart from the screen's loading, for the mockups.
struct WardrobePicker: View {
    let wardrobe: TenWardrobeStore

    @State private var place: CreatureAccessory.Place
    /// The card in the middle of the carousel, by its id; it starts on what Ten wears there.
    @State private var focused: String?

    /// Opens on the place of what is new, else on the head.
    init(wardrobe: TenWardrobeStore, place: CreatureAccessory.Place? = nil) {
        self.wardrobe = wardrobe
        let place = place ?? wardrobe.firstUnseen?.place ?? .head
        _place = State(initialValue: place)
        _focused = State(initialValue: Option(wardrobe.chosen(in: place)).id)
    }

    /// A thing, or none, as a card of the carousel.
    private struct Option: Identifiable {
        let accessory: CreatureAccessory?
        var id: String { accessory?.rawValue ?? "none" }

        init(_ accessory: CreatureAccessory?) { self.accessory = accessory }
    }

    private var options: [Option] {
        [Option(nil)] + AssistantWardrobe.things(in: place).map { Option($0) }
    }

    private var tryingOn: CreatureAccessory? { options.first { $0.id == focused }?.accessory }

    /// The place picked, its row opening on what is worn there.
    private var shownPlace: Binding<CreatureAccessory.Place> {
        Binding {
            place
        } set: { new in
            place = new
            focused = Option(wardrobe.chosen(in: new)).id
        }
    }

    /// Everything Ten wears, with what is tried on in this place.
    private var outfit: [CreatureAccessory] {
        CreatureAccessory.outfit(wardrobe.chosen.filter { $0.place != place } + [tryingOn].compactMap { $0 })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.lg) {
                ParticleCreature(mood: outfit.contains(.sleepMask) ? .asleep : .happy, isInteractive: true,
                                 accessories: outfit)
                    .frame(width: WardrobeMetrics.preview, height: WardrobeMetrics.preview)
                    .frame(maxWidth: .infinity)

                SegmentedPicker(
                    title: String(localized: "assistant.wardrobe.place"),
                    selection: shownPlace,
                    options: AssistantWardrobe.places.map { (label: AssistantWardrobe.name($0), value: $0) }
                )
                .screenPadding()

                PickerCarousel(
                    items: options,
                    focused: $focused,
                    chosen: Option(wardrobe.chosen(in: place)).id,
                    title: { AssistantWardrobe.name($0.accessory) },
                    condition: { option in
                        guard let accessory = option.accessory, !wardrobe.isOpen(accessory) else { return nil }
                        return AssistantWardrobeView.condition(accessory, progress: wardrobe.progress(accessory))
                    },
                    lockedLabel: String(localized: "assistant.wardrobe.locked")
                ) { option in
                    ParticleCreature(mood: option.accessory == .sleepMask ? .asleep : .idle, accessory: option.accessory)
                }
                // A row of its own for each place: it opens on what is worn there.
                .id(place)

                Text(String(localized: "assistant.wardrobe.footer"))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, AppSpacing.lg)
            }
            .padding(.vertical, AppSpacing.lg)
        }
        // "Wear it" in a moment over the wardrobe puts a thing on past the cards.
        .onChange(of: wardrobe.chosen(in: place)) { _, thing in
            focused = Option(thing).id
        }
        .onChange(of: focused) { _, id in
            // What is worn already, as when another place's row opens on it: nothing to put on.
            guard let id, let option = options.first(where: { $0.id == id }),
                  option.id != Option(wardrobe.chosen(in: place)).id else { return }
            HapticManager.selection()
            wardrobe.choose(option.accessory, for: place)
        }
    }
}

private enum WardrobeMetrics {
    /// Ten trying on, above the carousel.
    static let preview: CGFloat = 200
}

#Preview {
    NavigationStack {
        AssistantWardrobeView()
    }
}
