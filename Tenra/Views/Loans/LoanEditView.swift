//
//  LoanEditView.swift
//  Tenra
//
//  View for creating, editing, and converting accounts to loans/installments.
//  3 modes: new, edit, convert (mirrors DepositEditView pattern).
//  Migrated to hero-style UI with EditableHeroSection.
//

import SwiftUI

struct LoanEditView: View {
    let loansViewModel: LoansViewModel
    let account: Account?
    let onSave: (Account) -> Void
    /// What the person told Ten about a new loan: its fields start with it.
    var prefill: AgentFormPrefill? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(AppCoordinator.self) private var appCoordinator

    @State private var name: String = ""
    @State private var bankName: String = ""
    @State private var principalAmountText: String = ""
    @State private var currency: String = "KZT"
    @State private var selectedIconSource: IconSource? = nil
    @State private var loanType: LoanType = .annuity
    @State private var interestRateText: String = ""
    @State private var termMonthsText: String = ""
    @State private var paymentDay: Int = 1
    @State private var startDate: Date = Date()
    @State private var validationError: String? = nil

    // Default tagging — pre-fills LoanPaymentView / LoanEarlyRepaymentView for
    // every payment of this loan unless the user has already recorded one (then
    // that prior payment's category wins). Optional == no default.
    //
    // NOTE: `LoanInfo.defaultSubcategoryIds` stays as `[String]` for forward-
    // compatibility (multi-select may return later), but the loan-edit form
    // uses single-select dropdowns to mirror `SubscriptionEditView`'s style.
    @State private var defaultCategory: String? = nil
    @State private var defaultSubcategoryId: String? = nil
    /// What the form opened with: with something changed a swipe does not close it.
    @State private var baseline = FormBaseline<[AnyHashable]>()

    /// Resolves the active `CustomCategory.id` for the picked default category —
    /// needed to enumerate subcategory options.
    private var defaultCategoryId: String? {
        guard let name = defaultCategory else { return nil }
        // O(1) via index.
        if let store = appCoordinator.categoriesViewModel.transactionStore {
            return store.categoryIdByName[name.lowercased()]
        }
        return appCoordinator.categoriesViewModel.customCategories.first { $0.name == name }?.id
    }

    /// Active expense-catalog category names. Mirrors `LoanDetailView.expense
    /// PickerCategories` so the same options surface in both creation and
    /// payment flows. Excludes deleted/historical strings.
    private var expensePickerCategories: [String] {
        appCoordinator.categoriesViewModel.customCategories
            .filter { $0.type == .expense }
            .map(\.name)
            .sortedByCustomOrder(
                customCategories: appCoordinator.categoriesViewModel.customCategories,
                type: .expense
            )
    }

    /// Categories surfaced in the default-category dropdown. Always prefixed
    /// with a `nil` "no default" option so the user can clear the selection.
    private var categoryDropdownOptions: [(label: String, value: String?)] {
        let none: (label: String, value: String?) = (
            label: String(localized: "loan.noDefaultCategory", defaultValue: "Без категории"),
            value: nil
        )
        return [none] + expensePickerCategories.map { (label: $0, value: Optional($0)) }
    }

    /// Subcategories of the picked default category, prefixed with "no default".
    /// Empty (no rows beyond "None") when the picked category has no subcategories.
    private var subcategoryDropdownOptions: [(label: String, value: String?)] {
        let none: (label: String, value: String?) = (
            label: String(localized: "loan.noDefaultSubcategory", defaultValue: "Без подкатегории"),
            value: nil
        )
        guard let categoryId = defaultCategoryId else { return [none] }
        let subs = appCoordinator.categoriesViewModel
            .getSubcategoriesForCategory(categoryId)
            .map { (label: $0.name, value: Optional($0.id)) }
        return [none] + subs
    }

    /// `true` when the picked default category has at least one subcategory in
    /// the catalog — controls whether the second dropdown is rendered at all.
    private var defaultCategoryHasSubcategories: Bool {
        guard let categoryId = defaultCategoryId else { return false }
        return !appCoordinator.categoriesViewModel.getSubcategoriesForCategory(categoryId).isEmpty
    }


    /// True when converting a regular account → loan (account exists but has no loanInfo)
    private var isConverting: Bool {
        account != nil && account?.loanInfo == nil
    }

    private var isEditing: Bool {
        account != nil && account?.loanInfo != nil
    }

    private var title: String {
        if isConverting {
            return String(localized: "loan.convertTitle", defaultValue: "Convert to Loan")
        } else if isEditing {
            return String(localized: "loan.editTitle", defaultValue: "Edit Loan")
        } else {
            return String(localized: "loan.newTitle", defaultValue: "New Loan")
        }
    }

    private var isSaveDisabled: Bool {
        name.isEmpty || bankName.isEmpty || principalAmountText.isEmpty || termMonthsText.isEmpty
        || (loanType == .annuity && interestRateText.isEmpty)
    }

    /// Everything closing without saving would lose.
    private var fields: [AnyHashable] {
        [name, bankName, FormInput.number(principalAmountText), currency, selectedIconSource, loanType, FormInput.number(interestRateText),
         termMonthsText, paymentDay, startDate, defaultCategory, defaultSubcategoryId]
    }

    var body: some View {
        EditSheetContainer(
            title: title,
            isSaveDisabled: isSaveDisabled,
            hasChanges: baseline.isChanged(fields),
            wrapInForm: false,
            onSave: saveLoan,
            onCancel: { dismiss() }
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    // Hero Section: Icon, Name, Amount, Currency
                    EditableHeroSection(
                        iconSource: $selectedIconSource,
                        title: $name,
                        balance: $principalAmountText,
                        currency: $currency,
                        titlePlaceholder: String(localized: "loan.namePlaceholder", defaultValue: "e.g. Car Loan"),
                        config: .accountHero
                    )

                    // Validation Error
                    if let error = validationError {
                        InlineStatusText(message: error, type: .error)
                            .padding(.horizontal, AppSpacing.lg)
                    }

                    // Loan details: bank, type, interest rate
                    FormSection(header: String(localized: "loan.detailsSection", defaultValue: "Loan Details")) {
                        UniversalRow(String(localized: "loan.bankLabel", defaultValue: "Bank"), icon: "building.columns",
                                     accessory: .textField($bankName, placeholder: String(localized: "loan.bankPlaceholder", defaultValue: "Bank name")))

                        // Loan type — menu picker (default `.annuity`, i.e. "Credit").
                        // Locked once the loan exists because amortisation tables
                        // can't be retroactively flipped between annuity/installment.
                        UniversalRow(
                            String(localized: "loan.typePicker", defaultValue: "Type"),
                            icon: "creditcard",
                            hint: loanTypeHint,
                            accessory: .menu($loanType, options: LoanType.menuOptions)
                        )
                        .disabled(isEditing)

                        if loanType == .annuity {
                            UniversalRow(String(localized: "loan.interestRateLabel", defaultValue: "Rate (year)"), icon: "percent",
                                         accessory: .textField($interestRateText, placeholder: "0.0", keyboard: .decimalPad))
                        }
                    }

                    // Loan schedule: term, payment day, start date
                    FormSection(header: String(localized: "loan.scheduleSection", defaultValue: "Schedule")) {
                        UniversalRow(String(localized: "loan.termLabel", defaultValue: "Term (month)"), icon: "clock",
                                     accessory: .textField($termMonthsText, placeholder: "0", keyboard: .numberPad))

                        UniversalRow(String(localized: "loan.paymentDay", defaultValue: "Payment day"), icon: "calendar.badge.clock",
                                     accessory: .stepper($paymentDay, in: 1...31))

                        if !isEditing {
                            UniversalRow(
                                String(localized: "loan.startDate", defaultValue: "Loan start date"),
                                icon: "calendar",
                                accessory: .date($startDate)
                            )
                        }
                    }

                    // Default category + subcategories. These pre-fill the
                    // LoanPaymentView form for every payment of this loan, so
                    // recurring monthly payments don't require re-tagging from
                    // scratch. Stored on `LoanInfo`; empty == no default.
                    defaultTaggingSection
                }
                .padding(AppSpacing.lg)
            }
        }
        .onAppear {
            if let account = account, let loanInfo = account.loanInfo {
                // Editing existing loan
                name = account.name
                bankName = loanInfo.bankName
                principalAmountText = AmountInputFormatting.bindingString(for: loanInfo.originalPrincipal)
                currency = account.currency
                selectedIconSource = account.iconSource
                loanType = loanInfo.loanType
                interestRateText = AmountInputFormatting.bindingString(for: loanInfo.interestRateAnnual)
                termMonthsText = "\(loanInfo.termMonths)"
                paymentDay = loanInfo.paymentDay
                if let start = DateFormatters.dateFormatter.date(from: loanInfo.startDate) {
                    startDate = start
                }
                // Pre-fill default tagging from the persisted LoanInfo. Skip the
                // legacy `Loan Payment` sentinel in case it leaked into a default.
                if let stored = loanInfo.defaultCategory,
                   stored != TransactionType.loanPaymentCategoryName,
                   expensePickerCategories.contains(stored) {
                    defaultCategory = stored
                }
                // Single-default convention: pick the first stored id (legacy
                // multi-select rows collapse to their first entry).
                defaultSubcategoryId = loanInfo.defaultSubcategoryIds.first
            } else if let account = account {
                // Converting regular account → loan: pre-fill from account
                name = account.name
                currency = account.currency
                selectedIconSource = account.iconSource
                principalAmountText = AmountInputFormatting.bindingString(for: account.balance)
            } else {
                // New loan
                currency = "KZT"
                selectedIconSource = nil
                principalAmountText = ""
                interestRateText = ""
                termMonthsText = ""
                paymentDay = 1
                startDate = Date()
                if let prefill {
                    name = prefill.name ?? ""
                    bankName = prefill.bank ?? ""
                    if let code = prefill.currency { currency = code }
                    if let amount = prefill.amount { principalAmountText = AmountInputFormatting.bindingString(for: amount) }
                    if let rate = prefill.ratePercent { interestRateText = AmountInputFormatting.bindingString(for: rate) }
                    if let months = prefill.termMonths { termMonthsText = "\(months)" }
                    if let day = prefill.day { paymentDay = day }
                }
            }
            baseline.set(fields)
        }
    }

    /// Under the type: why it is locked once the loan exists, or what an installment is.
    private var loanTypeHint: String? {
        if isEditing {
            return String(localized: "loan.typeLockedHint", defaultValue: "Loan type cannot be changed after creation")
        }
        if loanType == .installment {
            return String(localized: "loan.installmentHint", defaultValue: "Installment = 0% interest, equal payments")
        }
        return nil
    }

    // MARK: - Default Tagging Section

    /// Subcategories belong to one category, so another category picked in the menu clears the
    /// subcategory. In the menu's binding, not in `onChange`: that one also heard the form fill
    /// itself in, lost the loan's own subcategory and took it for a change.
    private var pickedCategory: Binding<String?> {
        Binding(
            get: { defaultCategory },
            set: { picked in
                if picked != defaultCategory { defaultSubcategoryId = nil }
                defaultCategory = picked
            }
        )
    }

    @ViewBuilder
    private var defaultTaggingSection: some View {
        if !expensePickerCategories.isEmpty {
            FormSection(
                header: String(localized: "loan.defaultTagging", defaultValue: "Default category"),
                footer: String(
                    localized: "loan.defaultTaggingHint",
                    defaultValue: "Pre-fills the payment form. Last-used category from previous payments takes precedence."
                )
            ) {
                UniversalRow(
                    String(localized: "subscriptions.category", defaultValue: "Category"),
                    icon: "tag",
                    accessory: .menu(pickedCategory, options: categoryDropdownOptions)
                )

                if defaultCategoryHasSubcategories {
                    UniversalRow(
                        String(localized: "loan.subcategoryHeader", defaultValue: "Subcategory"),
                        icon: "tag.fill",
                        accessory: .menu($defaultSubcategoryId, options: subcategoryDropdownOptions)
                    )
                }
            }
        }
    }

    // MARK: - Save

    private func saveLoan() {
        guard let principalAmount = AmountFormatter.parse(principalAmountText) else {
            withAnimation(AppAnimation.contentSpring) {
                validationError = String(localized: "loan.error.invalidAmount", defaultValue: "Enter a valid amount")
            }
            HapticManager.error()
            return
        }
        guard let termMonths = Int(termMonthsText), termMonths > 0 else {
            withAnimation(AppAnimation.contentSpring) {
                validationError = String(localized: "loan.error.invalidTerm", defaultValue: "Enter a valid term")
            }
            HapticManager.error()
            return
        }

        let interestRate: Decimal
        if loanType == .annuity {
            guard let rate = AmountFormatter.parse(interestRateText) else {
                withAnimation(AppAnimation.contentSpring) {
                    validationError = String(localized: "loan.error.invalidRate", defaultValue: "Enter a valid interest rate")
                }
                HapticManager.error()
                return
            }
            interestRate = rate
        } else {
            interestRate = 0
        }
        validationError = nil

        let existingInfo = account?.loanInfo
        let startDateStr = isEditing
            ? (existingInfo?.startDate ?? DateFormatters.dateFormatter.string(from: startDate))
            : DateFormatters.dateFormatter.string(from: startDate)

        // Recalculate monthly payment when principal, rate, or term changed
        let shouldRecalculate: Bool
        if let existing = existingInfo {
            shouldRecalculate = principalAmount != existing.originalPrincipal
                || interestRate != existing.interestRateAnnual
                || termMonths != existing.termMonths
        } else {
            shouldRecalculate = true // New loan — always calculate
        }

        let monthlyPayment: Decimal?
        if shouldRecalculate {
            monthlyPayment = nil // LoanInfo.init will calculate via LoanPaymentService
        } else {
            monthlyPayment = existingInfo?.monthlyPayment
        }

        let loanInfo = LoanInfo(
            bankName: bankName,
            loanType: loanType,
            originalPrincipal: principalAmount,
            remainingPrincipal: existingInfo?.remainingPrincipal ?? principalAmount,
            interestRateAnnual: interestRate,
            interestRateHistory: existingInfo?.interestRateHistory,
            totalInterestPaid: existingInfo?.totalInterestPaid ?? 0,
            termMonths: termMonths,
            startDate: startDateStr,
            endDate: existingInfo?.endDate,
            monthlyPayment: monthlyPayment,
            paymentDay: paymentDay,
            paymentsMade: existingInfo?.paymentsMade ?? 0,
            lastPaymentDate: existingInfo?.lastPaymentDate,
            markedPaidThrough: existingInfo?.markedPaidThrough,
            earlyRepayments: existingInfo?.earlyRepayments ?? [],
            defaultCategory: defaultCategory,
            defaultSubcategoryIds: defaultSubcategoryId.map { [$0] } ?? []
        )

        let balance = NSDecimalNumber(decimal: principalAmount).doubleValue
        let newAccount = Account(
            id: account?.id ?? UUID().uuidString,
            name: name,
            currency: currency,
            iconSource: selectedIconSource,
            loanInfo: loanInfo,
            shouldCalculateFromTransactions: false,
            initialBalance: balance,
            order: account?.order
        )

        HapticManager.success()
        onSave(newAccount)
    }
}

// MARK: - Previews

#Preview("Loan Edit - New") {
    let coordinator = AppCoordinator()

    LoanEditView(
        loansViewModel: coordinator.loansViewModel,
        account: nil,
        onSave: { _ in }
    )
    .environment(coordinator)
}

#Preview("Loan Edit - Edit (Annuity)") {
    let coordinator = AppCoordinator()
    let sampleAccount = Account(
        id: "preview-loan",
        name: "Car Loan",
        currency: "KZT",
        iconSource: .brandService("halykbank.kz"),
        loanInfo: LoanInfo(
            bankName: "Halyk Bank",
            loanType: .annuity,
            originalPrincipal: 5_000_000,
            remainingPrincipal: 3_500_000,
            interestRateAnnual: 18.5,
            termMonths: 36,
            startDate: "2025-06-01",
            paymentDay: 15,
            paymentsMade: 9
        ),
        initialBalance: 5_000_000
    )

    LoanEditView(
        loansViewModel: coordinator.loansViewModel,
        account: sampleAccount,
        onSave: { _ in }
    )
    .environment(coordinator)
}

/// Exercises the installment branch: no interest-rate row should render and
/// the "0% interest, equal payments" hint replaces it.
#Preview("Loan Edit - Edit (Installment)") {
    let coordinator = AppCoordinator()
    let sampleAccount = Account(
        id: "preview-installment",
        name: "iPhone 17 Pro",
        currency: "KZT",
        iconSource: .brandService("kaspi.kz"),
        loanInfo: LoanInfo(
            bankName: "Kaspi Bank",
            loanType: .installment,
            originalPrincipal: 720_000,
            remainingPrincipal: 480_000,
            interestRateAnnual: 0,
            termMonths: 12,
            startDate: "2026-01-15",
            paymentDay: 15,
            paymentsMade: 4
        ),
        initialBalance: 720_000
    )

    LoanEditView(
        loansViewModel: coordinator.loansViewModel,
        account: sampleAccount,
        onSave: { _ in }
    )
    .environment(coordinator)
}

/// Convert-mode: regular account → loan. `loanInfo` is nil, so the form
/// pre-fills name/currency/balance from the account and the type picker is
/// editable (unlike Edit-mode).
#Preview("Loan Edit - Convert Account") {
    let coordinator = AppCoordinator()
    let regularAccount = Account(
        id: "preview-convert",
        name: "Mortgage",
        currency: "KZT",
        iconSource: .sfSymbol("house.fill"),
        initialBalance: 18_500_000
    )

    LoanEditView(
        loansViewModel: coordinator.loansViewModel,
        account: regularAccount,
        onSave: { _ in }
    )
    .environment(coordinator)
}

/// Edit-mode for a loan that already carries default category/subcategory
/// tagging — verifies both dropdowns appear with the persisted values.
#Preview("Loan Edit - With Default Tagging") {
    let coordinator = AppCoordinator()
    let defaultCategory = coordinator.categoriesViewModel.customCategories
        .first { $0.type == .expense }?.name
    let firstSubId = defaultCategory
        .flatMap { name in
            coordinator.categoriesViewModel.customCategories.first { $0.name == name }?.id
        }
        .flatMap { coordinator.categoriesViewModel.getSubcategoriesForCategory($0).first?.id }

    let sampleAccount = Account(
        id: "preview-tagged",
        name: "Renovation Loan",
        currency: "KZT",
        iconSource: .brandService("kaspi.kz"),
        loanInfo: LoanInfo(
            bankName: "Kaspi Bank",
            loanType: .annuity,
            originalPrincipal: 3_000_000,
            remainingPrincipal: 2_100_000,
            interestRateAnnual: 22.0,
            termMonths: 24,
            startDate: "2025-09-01",
            paymentDay: 5,
            paymentsMade: 8,
            defaultCategory: defaultCategory,
            defaultSubcategoryIds: firstSubId.map { [$0] } ?? []
        ),
        initialBalance: 3_000_000
    )

    LoanEditView(
        loansViewModel: coordinator.loansViewModel,
        account: sampleAccount,
        onSave: { _ in }
    )
    .environment(coordinator)
}
