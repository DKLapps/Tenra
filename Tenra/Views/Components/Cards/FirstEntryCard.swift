//
//  FirstEntryCard.swift
//  Tenra
//
//  "Shall we log your first expense?" from Ten on Home, for someone who has recorded nothing: an
//  adapter over DesignKit's NoticeCard with the person's first categories as its answers, each
//  opening the add form. In 1.11-1.12 most people without a record left Home within its first
//  minute. Written on the phone: no consent, no request to the server, no answer of Ten's spent.
//

import SwiftUI

struct FirstEntryCard: View {
    /// UserDefaults: the card's ✕ was tapped (ContentView).
    static let hiddenKey = "home.firstEntryCard.hidden"
    /// How many categories it offers.
    static let choiceCount = 3

    let categories: [CustomCategory]
    /// Ten's header over the card; off when a notice of his is above with the same one.
    let showsHeader: Bool
    let onPick: (CustomCategory) -> Void
    let onHide: () -> Void

    /// Ten waves once, a moment after the card settles.
    @State private var waves = 0

    /// The categories it offers, in the grid's order; none hides the card. Only for someone
    /// without a single record.
    static func choices(from categories: [CustomCategory], recordCount: Int, hidden: Bool) -> [CustomCategory] {
        guard recordCount == 0, !hidden else { return [] }
        return Array(categories.filter { $0.type == .expense }.sortedByOrder().prefix(choiceCount))
    }

    var body: some View {
        // The header 12 pt above the card, as Ten's other notices (AssistantNoticesSection).
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            if showsHeader {
                SectionHeader(String(localized: "assistant.notice.title"))
            }
            NoticeCard(
                title: String(localized: "home.firstEntry.title"),
                message: String(localized: "home.firstEntry.message"),
                choices: categories.map { SuggestionChip(id: $0.id, $0.name, icon: $0.iconSource, tint: $0.color) },
                onChoose: { chip in
                    guard let category = categories.first(where: { $0.id == chip.id }) else { return }
                    HapticManager.light()
                    onPick(category)
                },
                hideLabel: String(localized: "assistant.notice.hide"),
                onHide: onHide
            ) {
                ParticleCreature(mood: .happy, style: .compact)
                    .creatureGesture(.wave, trigger: waves)
                    .frame(width: NoticeCardMetrics.leadingSize, height: NoticeCardMetrics.leadingSize)
                    .accessibilityHidden(true)
            }
            .accessibilityIdentifier("home.firstEntryCard")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            guard waves == 0 else { return }
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            waves += 1
        }
    }
}

#Preview {
    FirstEntryCard(categories: [], showsHeader: true, onPick: { _ in }, onHide: {})
        .screenPadding()
}
