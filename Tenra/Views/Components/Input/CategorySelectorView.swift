//
//  CategorySelectorView.swift
//  Tenra
//
//  Category picker of the money forms (edit a transaction, a voice entry, a receipt, a loan
//  payment, a Wallet merchant): every category as a chip with its icon in its colour, in a row
//  that scrolls sideways, the chosen one tinted and scrolled into view when the form opens or
//  the form picks another; a chip tapped here stays where it is. The chips and the row are
//  the subcategory chips' under it: DesignKit's `UniversalFilterButton` in a
//  `UniversalCarousel(config: .filter)`.
//

import SwiftUI

struct CategorySelectorView: View {
    let categories: [String]
    let type: TransactionType
    let customCategories: [CustomCategory]
    @Binding var selectedCategory: String?
    let onSelectionChange: ((String?) -> Void)?
    let emptyStateMessage: String?
    let warningMessage: String?

    /// The chip the row scrolls into view: the chosen one when the form opens, then one the
    /// form picks (a voice entry, a receipt). Not one tapped here: centring it moved the whole
    /// row under the finger, so the next tap landed on another category.
    @State private var scrollTarget: AnyHashable?
    /// The category tapped here last, so its change does not scroll the row.
    @State private var tappedCategory: String?

    init(
        categories: [String],
        type: TransactionType,
        customCategories: [CustomCategory],
        selectedCategory: Binding<String?>,
        onSelectionChange: ((String?) -> Void)? = nil,
        emptyStateMessage: String? = nil,
        warningMessage: String? = nil
    ) {
        self.categories = categories
        self.type = type
        self.customCategories = customCategories
        self._selectedCategory = selectedCategory
        self.onSelectionChange = onSelectionChange
        self.emptyStateMessage = emptyStateMessage
        self.warningMessage = warningMessage
        self._scrollTarget = State(initialValue: selectedCategory.wrappedValue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            if categories.isEmpty {
                if let message = emptyStateMessage {
                    Text(message)
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(AppSpacing.lg)
                }
            } else {
                UniversalCarousel(
                    config: .filter,
                    scrollToId: $scrollTarget
                ) {
                    ForEach(categories, id: \.self) { category in
                        chip(category)
                            .id(category)
                    }
                }
            }

            if let warning = warningMessage {
                InlineStatusText(message: warning, type: .warning)
                    .padding(.horizontal, AppSpacing.sm)
            }
        }
        .onChange(of: selectedCategory) { _, newValue in
            if newValue != tappedCategory { scrollTarget = newValue }
        }
    }

    private func chip(_ category: String) -> some View {
        let style = CategoryStyleHelper.cached(category: category, type: type, customCategories: customCategories)
        return UniversalFilterButton(
            title: category,
            isSelected: selectedCategory == category,
            showChevron: false,
            onTap: {
                HapticManager.selection()
                tappedCategory = category
                selectedCategory = category
                onSelectionChange?(category)
            }
        ) {
            Icon(style.iconName, size: AppIconSize.sm, tint: .monochrome(style.iconColor))
        }
        .accessibilityLabel(String(format: String(localized: "accessibility.category.label"), category))
    }
}

#Preview {
    @Previewable @State var selectedCategory: String? = "Transport"

    return VStack {
        CategorySelectorView(
            categories: ["Food", "Transport", "Shopping", "Entertainment", "Health", "Home"],
            type: .expense,
            customCategories: [],
            selectedCategory: $selectedCategory,
            emptyStateMessage: nil,
            warningMessage: nil
        )

        CategorySelectorView(
            categories: [],
            type: .expense,
            customCategories: [],
            selectedCategory: $selectedCategory,
            emptyStateMessage: "No categories available",
            warningMessage: nil
        )
    }
    .padding(.vertical)
}
