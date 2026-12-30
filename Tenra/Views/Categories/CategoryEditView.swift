//
//  CategoryEditView.swift
//  Tenra
//
//  Migrated to hero-style UI (Phase 16 - 2026-02-16)
//  Uses EditableHeroSection with color picker and beautiful animations
//

import SwiftUI

struct CategoryEditView: View {
    let categoriesViewModel: CategoriesViewModel
    let transactionsViewModel: TransactionsViewModel
    let category: CustomCategory?
    let type: TransactionType
    let onSave: (CustomCategory) -> Void
    let onCancel: () -> Void
    /// What the person told Ten about a new category: its name and, for expenses, a budget; for an
    /// existing one without a limit, the limit to start from (Analytics, "Set a limit").
    var prefill: AgentFormPrefill? = nil

    @State private var name: String = ""
    @State private var selectedIconSource: IconSource? = .sfSymbol("banknote.fill")
    @State private var selectedColor: String = "#3b82f6"
    @State private var showingSubcategoryManager = false
    @State private var validationError: String? = nil

    // Budget fields (only for expense categories)
    @State private var budgetAmount: String = ""
    @State private var selectedPeriod: CustomCategory.BudgetPeriod = .monthly
    @State private var resetDay: Int = 1
    /// What the form opened with: with something changed a swipe does not close it.
    @State private var baseline = FormBaseline<[AnyHashable]>()

    private var parsedBudget: Double? {
        guard type == .expense, !budgetAmount.isEmpty, let amount = Double(budgetAmount), amount > 0 else {
            return nil
        }
        return amount
    }

    private var linkedSubcategories: [Subcategory] {
        guard let category = category else { return [] }
        return categoriesViewModel.getSubcategoriesForCategory(category.id)
    }

    /// Everything closing without saving would lose.
    private var fields: [AnyHashable] {
        [name, selectedIconSource, selectedColor, budgetAmount, selectedPeriod, resetDay]
    }

    var body: some View {
        EditSheetContainer(
            title: category == nil ? String(localized: "modal.newCategory") : String(localized: "modal.editCategory"),
            isSaveDisabled: name.isEmpty,
            hasChanges: baseline.isChanged(fields),
            wrapInForm: false,
            onSave: saveCategory,
            onCancel: onCancel
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.xxl) {
                    // Hero Section with Icon and Name
                    EditableHeroSection(
                        iconSource: $selectedIconSource,
                        title: $name,
                        iconTintColor: selectedColor,
                        titlePlaceholder: String(localized: "category.namePlaceholder"),
                        config: .categoryHero
                    )

                    // Color Picker
                    FormSection {
                        UniversalRow(String(localized: "common.color"), accessory: .colors($selectedColor))
                    }

                    // Validation Error
                    if let error = validationError {
                        InlineStatusText(message: error, type: .error)
                            .padding(.horizontal, AppSpacing.lg)
                    }

                    // Budget Settings Section (expense categories only)
                    if type == .expense {
                        BudgetSettingsSection(
                            header: String(localized: "category.budget", defaultValue: "Budget"),
                            budgetAmount: $budgetAmount,
                            selectedPeriod: $selectedPeriod,
                            resetDay: $resetDay
                        )
                    }

                    // Subcategories Section (edit mode only)
                    if category != nil {
                        FormSection {
                            UniversalRow(
                                String(localized: "category.manageSubcategories"),
                                icon: "list.bullet",
                                value: "\(linkedSubcategories.count)",
                                accessory: .action {
                                    HapticManager.light()
                                    showingSubcategoryManager = true
                                }
                            )
                        }
                    }
                }
                .screenPadding()
            }
        }
        .sheet(isPresented: $showingSubcategoryManager) {
            SubcategoryReorderView(
                categoriesViewModel: categoriesViewModel,
                categoryId: category?.id ?? ""
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onAppear {
            if let category = category {
                name = category.name
                selectedIconSource = category.iconSource
                selectedColor = category.colorHex

                // Load budget fields if exists
                if let amount = category.budgetAmount {
                    budgetAmount = String(Int(amount))
                } else {
                    budgetAmount = type == .expense ? prefill?.amount.map { String(NSDecimalNumber(decimal: $0).intValue) } ?? "" : ""
                }
                selectedPeriod = category.budgetPeriod
                resetDay = category.budgetResetDay
            } else if let prefill {
                name = prefill.name ?? ""
                if type == .expense, let amount = prefill.amount {
                    budgetAmount = String(NSDecimalNumber(decimal: amount).intValue)
                }
            }
            baseline.set(fields)
        }
    }

    // MARK: - Save Category

    private func saveCategory() {
        // Validate name
        guard !name.isEmpty else {
            withAnimation(AppAnimation.contentSpring) {
                validationError = String(localized: "error.categoryNameRequired")
            }
            HapticManager.error()
            return
        }

        // Clear validation error
        validationError = nil

        let newCategory = CustomCategory(
            id: category?.id ?? UUID().uuidString,
            name: name,
            iconSource: selectedIconSource ?? .sfSymbol("star.fill"),
            colorHex: selectedColor,
            type: type,
            budgetAmount: parsedBudget,
            budgetPeriod: selectedPeriod,
            budgetResetDay: resetDay,
            order: category?.order
        )

        HapticManager.success()
        onSave(newCategory)
    }
}

#Preview("Category Edit View - New") {
    let coordinator = AppCoordinator()

    CategoryEditView(
        categoriesViewModel: coordinator.categoriesViewModel,
        transactionsViewModel: coordinator.transactionsViewModel,
        category: nil,
        type: .expense,
        onSave: { _ in },
        onCancel: {}
    )
}

#Preview("Category Edit View - Edit") {
    let coordinator = AppCoordinator()
    let sampleCategory = CustomCategory(
        id: "preview",
        name: "Food",
        iconSource: .sfSymbol("fork.knife"),
        colorHex: "#ec4899",
        type: .expense,
        budgetAmount: 10000,
        budgetPeriod: .monthly,
        budgetResetDay: 1
    )

    CategoryEditView(
        categoriesViewModel: coordinator.categoriesViewModel,
        transactionsViewModel: coordinator.transactionsViewModel,
        category: sampleCategory,
        type: .expense,
        onSave: { _ in },
        onCancel: {}
    )
}
