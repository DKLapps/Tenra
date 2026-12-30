//
//  DepositEditView.swift
//  Tenra
//
//  View for creating and editing deposits
//

import SwiftUI

struct DepositEditView: View {
    let depositsViewModel: DepositsViewModel
    let account: Account?
    let onSave: (Account) -> Void
    /// Optional toolbar action — when set (editing an existing deposit), shows a
    /// "Link interest payments" button that closes this sheet and opens the link view.
    var onLinkPayments: (() -> Void)? = nil
    /// What the person told Ten about a new deposit: its fields start with it.
    var prefill: AgentFormPrefill? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var bankName: String = ""
    @State private var principalBalanceText: String = ""
    @State private var currency: String = "KZT"
    @State private var selectedIconSource: IconSource? = nil
    @State private var interestRateText: String = ""
    @State private var interestPostingDay: Int = 1
    @State private var capitalizationEnabled: Bool = true
    @State private var dayCount: DepositDayCount = .defaultForNewDeposits
    /// A deposit to take money from any time: "For today" counts it (DepositInfo.countsForToday).
    @State private var countsForToday: Bool = false
    /// What the form opened with: with something changed a swipe does not close it.
    @State private var baseline = FormBaseline<[AnyHashable]>()

    /// True when converting a regular account → deposit (account exists but has no depositInfo)
    private var isConverting: Bool {
        account != nil && account?.depositInfo == nil
    }

    /// Everything closing without saving would lose.
    private var fields: [AnyHashable] {
        [name, bankName, FormInput.number(principalBalanceText), currency, selectedIconSource, FormInput.number(interestRateText),
         interestPostingDay, capitalizationEnabled, dayCount, countsForToday]
    }

    var body: some View {
        EditSheetContainer(
            title: isConverting ? String(localized: "deposit.convertTitle", defaultValue: "Convert to Deposit") : (account == nil ? String(localized: "deposit.new") : String(localized: "deposit.editTitle")),
            isSaveDisabled: name.isEmpty || bankName.isEmpty || principalBalanceText.isEmpty || interestRateText.isEmpty,
            hasChanges: baseline.isChanged(fields),
            wrapInForm: false,
            onSave: saveDeposit,
            onCancel: { dismiss() }
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    // Hero Section: Icon, Name, Balance, Currency
                    EditableHeroSection(
                        iconSource: $selectedIconSource,
                        title: $name,
                        balance: $principalBalanceText,
                        currency: $currency,
                        titlePlaceholder: String(localized: "deposit.namePlaceholder"),
                        config: .accountHero
                    )

                    // Bank name + interest rate grouped in one card
                    FormSection(header: String(localized: "deposit.bankDetails", defaultValue: "Bank & Rate")) {
                        UniversalRow(String(localized: "deposit.bank"), icon: "building.columns",
                                     accessory: .textField($bankName, placeholder: String(localized: "deposit.bankNamePlaceholder")))

                        UniversalRow(String(localized: "deposit.interestRate"), icon: "percent",
                                     accessory: .textField($interestRateText, placeholder: "0.0", keyboard: .decimalPad))

                        // How the bank counts days: 30/360 for most Kazakh banks,
                        // actual days / 365 or 366 in Russia (DepositDayCount).
                        UniversalRow(
                            String(localized: "deposit.dayCount.title"),
                            icon: "divide",
                            hint: String(localized: "deposit.dayCount.hint"),
                            accessory: .menu($dayCount, options: DepositDayCount.allCases.map { (label: $0.localizedTitle, value: $0) })
                        )
                    }

                    // Posting day + capitalization grouped in one card
                    FormSection(header: String(localized: "deposit.schedule", defaultValue: "Schedule")) {
                        UniversalRow(String(localized: "deposit.dayOfMonth"), icon: "calendar.badge.clock",
                                     accessory: .stepper($interestPostingDay, in: 1...31))

                        UniversalRow(
                            String(localized: "deposit.enableCapitalization"),
                            icon: "arrow.triangle.2.circlepath",
                            hint: String(localized: "deposit.capitalizationHint"),
                            accessory: .toggle($capitalizationEnabled)
                        )
                    }

                    // Money to withdraw any time: "For today" and Ten's forecast count it with
                    // the cards and the cash (Account.countsForToday).
                    FormSection {
                        UniversalRow(
                            String(localized: "deposit.countsForToday"),
                            icon: "sun.max",
                            hint: String(localized: "deposit.countsForToday.hint"),
                            accessory: .toggle($countsForToday)
                        )
                    }
                }
                .screenPadding()
                .padding(.top, AppSpacing.md)
            }
            .toolbar {
                // Merges with EditSheetContainer's xmark/checkmark toolbar.
                if let onLinkPayments, account?.depositInfo != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: onLinkPayments) {
                            Image(symbol: "link.badge.plus")
                        }
                        .accessibilityLabel(String(localized: "deposit.linkInterest.title", defaultValue: "Link Interest Payments"))
                    }
                }
            }
        }
        .onAppear {
            if let account = account, let depositInfo = account.depositInfo {
                // Editing existing deposit
                name = account.name
                bankName = depositInfo.bankName
                principalBalanceText = AmountInputFormatting.bindingString(for: Decimal(account.balance))
                currency = account.currency
                selectedIconSource = account.iconSource
                interestRateText = AmountInputFormatting.bindingString(for: depositInfo.interestRateAnnual)
                interestPostingDay = depositInfo.interestPostingDay
                capitalizationEnabled = depositInfo.capitalizationEnabled
                dayCount = depositInfo.dayCount
                countsForToday = depositInfo.countsForToday
            } else if let account = account {
                // Converting regular account → deposit: pre-fill from account
                name = account.name
                currency = account.currency
                selectedIconSource = account.iconSource
                principalBalanceText = AmountInputFormatting.bindingString(for: account.balance)
            } else {
                // New deposit
                currency = "KZT"
                selectedIconSource = nil
                principalBalanceText = ""
                interestRateText = ""
                interestPostingDay = 1
                capitalizationEnabled = true
                if let prefill {
                    name = prefill.name ?? ""
                    bankName = prefill.bank ?? ""
                    if let code = prefill.currency { currency = code }
                    if let amount = prefill.amount { principalBalanceText = AmountInputFormatting.bindingString(for: amount) }
                    if let rate = prefill.ratePercent { interestRateText = AmountInputFormatting.bindingString(for: rate) }
                    if let day = prefill.day { interestPostingDay = day }
                }
            }
            baseline.set(fields)
        }
    }
}

// MARK: - Save

extension DepositEditView {
    private func saveDeposit() {
        guard let principalBalance = AmountFormatter.parse(principalBalanceText),
              let interestRate = AmountFormatter.parse(interestRateText) else {
            return
        }

        // When editing, preserve accumulated state (rate history, accruals, etc.)
        let existingInfo = account?.depositInfo

        // For conversion (or new deposit): set lastInterestCalculationDate
        // to the most recent posting day so interest accumulates correctly.
        let lastCalcDate: String?
        let lastPostingMonth: String?
        if let existing = existingInfo {
            lastCalcDate = existing.lastInterestCalculationDate
            lastPostingMonth = existing.lastInterestPostingMonth
        } else {
            let (calcDate, postMonth) = Self.computeInitialDates(postingDay: interestPostingDay)
            lastCalcDate = calcDate
            lastPostingMonth = postMonth
        }

        let depositInfo = DepositInfo(
            bankName: bankName,
            initialPrincipal: existingInfo?.initialPrincipal ?? principalBalance,
            capitalizationEnabled: capitalizationEnabled,
            interestRateAnnual: interestRate,
            interestRateHistory: existingInfo?.interestRateHistory,
            interestPostingDay: interestPostingDay,
            lastInterestCalculationDate: lastCalcDate,
            lastInterestPostingMonth: lastPostingMonth,
            interestAccruedForCurrentPeriod: existingInfo?.interestAccruedForCurrentPeriod ?? 0,
            startDate: existingInfo?.startDate,
            // Preserve the conversion marker across edits of an already-converted deposit;
            // losing it would re-expose the inherited history to the recalc sum. For a fresh
            // conversion existingInfo is nil here — AccountsViewModel.updateDeposit stamps it.
            conversionTimestamp: existingInfo?.conversionTimestamp,
            // New and converted deposits start on 30/360 (the picker's default); an
            // edit keeps whatever the deposit had unless the user changes it.
            dayCount: dayCount,
            countsForToday: countsForToday
        )

        let balance = NSDecimalNumber(decimal: principalBalance).doubleValue
        let newAccount = Account(
            id: account?.id ?? UUID().uuidString,
            name: name,
            currency: currency,
            iconSource: selectedIconSource,
            depositInfo: depositInfo,
            shouldCalculateFromTransactions: false,
            initialBalance: balance,
            order: account?.order
        )
        HapticManager.success()
        onSave(newAccount)
    }
}

// MARK: - Helpers

extension DepositEditView {
    /// Compute initial dates for a new/converted deposit based on posting day.
    /// Returns (lastInterestCalculationDate, lastInterestPostingMonth).
    /// E.g. postingDay=3, today=March 5 → calcDate="2026-03-03", postMonth="2026-03-01"
    /// E.g. postingDay=20, today=March 5 → calcDate="2026-02-20", postMonth="2026-02-01"
    static func computeInitialDates(postingDay: Int) -> (String, String) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        // Build this month's posting date
        var components = calendar.dateComponents([.year, .month], from: today)
        components.day = min(postingDay, calendar.range(of: .day, in: .month, for: today)?.upperBound.advanced(by: -1) ?? postingDay)
        let thisMonthPosting = calendar.date(from: components) ?? today

        let postingDate: Date
        if thisMonthPosting <= today {
            // Posting day already passed this month — use this month's posting date
            postingDate = thisMonthPosting
        } else {
            // Posting day hasn't arrived yet — use last month's posting date
            if let prevMonth = calendar.date(byAdding: .month, value: -1, to: today) {
                var prevComponents = calendar.dateComponents([.year, .month], from: prevMonth)
                let lastDay = calendar.range(of: .day, in: .month, for: prevMonth)?.upperBound.advanced(by: -1) ?? postingDay
                prevComponents.day = min(postingDay, lastDay)
                postingDate = calendar.date(from: prevComponents) ?? today
            } else {
                postingDate = today
            }
        }

        let calcDate = DateFormatters.dateFormatter.string(from: postingDate)

        // lastInterestPostingMonth = start of the month containing postingDate
        let monthComponents = calendar.dateComponents([.year, .month], from: postingDate)
        let monthStart = calendar.date(from: monthComponents) ?? postingDate
        let postMonth = DateFormatters.dateFormatter.string(from: monthStart)

        return (calcDate, postMonth)
    }
}

// MARK: - Previews

#Preview("Deposit Edit View - New") {
    let coordinator = AppCoordinator()
    NavigationStack {
        DepositEditView(
            depositsViewModel: coordinator.depositsViewModel,
            account: nil,
            onSave: { _ in }
        )
    }
}

#Preview("Deposit Edit View - Edit") {
    let coordinator = AppCoordinator()
    let sampleAccount = Account(
        id: "test",
        name: "Halyk Deposit",
        currency: "KZT",
        iconSource: .brandService("halykbank.kz"),
        depositInfo: DepositInfo(
            bankName: "Halyk Bank",
            initialPrincipal: Decimal(1000000),
            capitalizationEnabled: true,
            interestRateAnnual: Decimal(12.5),
            interestPostingDay: 15
        ),
        initialBalance: 1000000
    )

    NavigationStack {
        DepositEditView(
            depositsViewModel: coordinator.depositsViewModel,
            account: sampleAccount,
            onSave: { _ in }
        )
    }
}
