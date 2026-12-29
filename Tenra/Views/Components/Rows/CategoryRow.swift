//
//  CategoryRow.swift
//  Tenra
//
//  Category card of the categories list (DesignKit 8.0.0's `CardList`). Adapter over DesignKit's
//  `AmountRow` (a `.limit` row): the category, its budget, the tap, the over-budget haptic and
//  the VoiceOver label stay here. No swipe actions: Edit and Delete are the card's context menu.
//

import SwiftUI

struct CategoryRow: View, Equatable {
    let category: CustomCategory
    let isDefault: Bool
    let budgetProgress: BudgetProgress?
    let currency: String
    /// Opens the category; nil in a `CardList(onOpen:)`, which takes the taps on the whole card.
    let onEdit: (() -> Void)?

    /// Equatable conformance compares the rendering-affecting inputs only —
    /// closures are intentionally ignored (their captured state changes don't
    /// alter the rendered output). With `.equatable()` applied at the call site,
    /// SwiftUI can skip body re-evals when neither the category nor its budget
    /// progress changed.
    static func == (lhs: CategoryRow, rhs: CategoryRow) -> Bool {
        lhs.category == rhs.category
            && lhs.isDefault == rhs.isDefault
            && lhs.budgetProgress == rhs.budgetProgress
            && lhs.currency == rhs.currency
    }

    private var categoryAccessibilityLabel: String {
        var parts = [category.name]
        if let progress = budgetProgress {
            parts.append(String(format: String(localized: "accessibility.category.budgetProgress"), Int(progress.percentage)))
            if progress.isOverBudget {
                parts.append(String(localized: "accessibility.category.overBudget"))
            }
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        Group {
            if let onEdit {
                Button(action: onEdit) {
                    content
                }
                .buttonStyle(.plain)
            } else {
                content
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(categoryAccessibilityLabel)
        // Budget overflow haptic — fires when spending first crosses 100 %
        .onChange(of: budgetProgress?.isOverBudget) { _, isOver in
            if isOver == true { HapticManager.warning() }
        }
    }

    private var content: some View {
        AmountRow(
            category.name,
            leading: .tinted(category.iconSource, category.color),
            value: .limit(
                budgetProgress.map { LimitProgress($0) },
                placeholder: category.type == .expense ? String(localized: "category.noBudgetSet") : nil
            ),
            currency: currency,
            style: .list
        )
        // The whole row takes the tap, the space between the name and the budget too.
        .contentShape(Rectangle())
    }
}

#Preview {
    let sampleCategory = CustomCategory(
        id: "test",
        name: "Food",
        iconSource: .sfSymbol("fork.knife"),
        colorHex: "#3b82f6",
        type: .expense
    )

    List {
        CategoryRow(
            category: sampleCategory,
            isDefault: false,
            budgetProgress: nil,
            currency: "KZT",
            onEdit: {}
        )
        .padding(.vertical, AppSpacing.xs)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowSeparator(.hidden)
    }
    .listStyle(PlainListStyle())
}
