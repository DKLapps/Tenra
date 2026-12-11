//
//  AssistantPlanCard.swift
//  Tenra
//
//  The card of a set of changes Ten proposes at once (`propose_changes`, AgentChangePlan;
//  docs/plans/2026-12-10-ten-full-agent.md §3 and §5.2): one row per change with its reason
//  and a tick, then "Apply N". Unticked changes are left out; once applied, one Undo takes
//  them all back.
//

import SwiftUI

struct AssistantPlanCard: View {
    let book: AgentDraftBook
    let draftId: String
    let plan: AgentChangePlan

    var body: some View {
        let state = book.states[draftId] ?? .pending
        let editable = state == .pending || state == .failed
        AssistantCard {
            ForEach(plan.changes) { change in
                let included = !plan.excluded.contains(change.id)
                if editable {
                    UniversalRow(
                        Self.title(change),
                        icon: Self.icon(change.kind),
                        hint: Self.hint(change),
                        accessory: .checkmark(isSelected: included) {
                            book.setIncluded(!included, change: change.id, in: draftId)
                            HapticManager.selection()
                        }
                    )
                } else if included {
                    ItemRow(
                        Self.title(change),
                        meta: [MetaLine([.text(Self.hint(change))])],
                        leading: .symbol(Self.icon(change.kind)),
                        style: .large
                    )
                    .accessibilityElement(children: .combine)
                }
            }
            footer(state)
        }
        .animation(AppAnimation.smooth, value: state)
    }

    @ViewBuilder
    private func footer(_ state: AgentDraftState) -> some View {
        switch state {
        case .pending, .saving:
            DSButton(
                String(format: String(localized: "assistant.plan.apply"), plan.includedCount),
                systemImage: "checkmark",
                fullWidth: true,
                isLoading: state == .saving
            ) {
                Task {
                    await book.save(draftId)
                    if case .saved? = book.states[draftId] { HapticManager.success() } else { HapticManager.error() }
                }
            }
            .disabled(plan.includedCount == 0)
            .padding(.vertical, AppSpacing.md)
        case .saved:
            HStack {
                InlineStatusText(
                    message: String(format: String(localized: "assistant.plan.applied"), plan.includedCount),
                    type: .success
                )
                Spacer()
                DSButton(String(localized: "assistant.draft.undo"), appearance: .flat, size: .small) {
                    Task { await book.undo(draftId) }
                }
            }
            .padding(.vertical, AppSpacing.md)
        case .undone:
            InlineStatusText(message: String(localized: "assistant.draft.restored"), type: .info)
                .padding(.vertical, AppSpacing.md)
        case .failed:
            InlineStatusText(message: String(localized: "assistant.draft.failed"), type: .error)
                .padding(.vertical, AppSpacing.md)
            DSButton(
                String(format: String(localized: "assistant.plan.apply"), plan.includedCount),
                systemImage: "arrow.clockwise",
                fullWidth: true
            ) {
                Task { await book.save(draftId) }
            }
            .disabled(plan.includedCount == 0)
            .padding(.vertical, AppSpacing.md)
        }
    }

    /// What the change does, in a line: names and arrows, the words only where they are needed.
    static func title(_ change: AgentChangePlan.Change) -> String {
        let target = change.target ?? ""
        switch change.kind {
        case .rename, .merge, .moveMerchant:
            return "\(change.subject) → \(target)"
        case .toSubcategory:
            // The target is "category|subcategory".
            let parts = target.split(separator: "|", maxSplits: 1).map(String.init)
            return String(format: String(localized: "assistant.plan.toSubcategory"), change.subject, parts.first ?? target)
        case .delete:
            return String(format: String(localized: "assistant.plan.delete"), change.subject)
        case .addSubcategory:
            return String(format: String(localized: "assistant.plan.addSubcategory"), change.subject, target)
        case .newCategory:
            return String(format: String(localized: "assistant.plan.newCategory"), change.subject)
        }
    }

    /// Why, then how many records it touches and a budget it takes away.
    static func hint(_ change: AgentChangePlan.Change) -> String {
        var parts = [change.reason]
        if change.records > 0 {
            parts.append(String(format: String(localized: "assistant.draft.recordsCount"), change.records))
        }
        if change.budgetLost { parts.append(String(localized: "assistant.plan.budgetLost")) }
        return parts.joined(separator: " · ")
    }

    static func icon(_ kind: AgentChangePlan.Kind) -> String {
        switch kind {
        case .rename: "pencil"
        case .merge: "arrow.triangle.merge"
        case .toSubcategory: "arrow.turn.down.right"
        case .delete: "trash"
        case .moveMerchant: "storefront"
        case .addSubcategory: "plus.square.on.square"
        case .newCategory: "plus.circle"
        }
    }
}
