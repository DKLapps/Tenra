//
//  LoanPayAllView.swift
//  Tenra
//
//  View for paying all monthly loan payments at once
//  from a selected source bank account.
//

import SwiftUI

struct LoanPayAllView: View {
    let activeLoans: [Account]
    let availableAccounts: [Account]
    let currency: String
    /// Default amount per loan id (e.g. last actual payment). Falls back to
    /// `loanInfo.monthlyPayment` when missing.
    var defaultAmounts: [String: Decimal] = [:]
    /// Receives per-loan amount overrides keyed by loan account id, the source
    /// account id, and the date string.
    let onPayAll: ([String: Decimal], String, String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var paymentDate: Date = Date()
    @State private var selectedSourceAccountId: String = ""
    @State private var amountOverrides: [String: String] = [:]
    /// What the form opened with: with something changed a swipe does not close it.
    @State private var baseline = FormBaseline<[AnyHashable]>()

    private func defaultAmount(for loan: Account) -> Decimal {
        defaultAmounts[loan.id] ?? loan.loanInfo?.monthlyPayment ?? 0
    }

    private func parsedAmount(for loan: Account) -> Decimal {
        if let raw = amountOverrides[loan.id],
           let parsed = AmountFormatter.parse(raw),
           parsed > 0 {
            return parsed
        }
        return defaultAmount(for: loan)
    }

    private var totalPayment: Decimal {
        activeLoans.reduce(Decimal(0)) { $0 + parsedAmount(for: $1) }
    }

    /// Everything closing without saving would lose.
    private var fields: [AnyHashable] {
        [paymentDate, selectedSourceAccountId, amountOverrides]
    }

    var body: some View {
        EditSheetContainer(
            title: String(localized: "loan.payAllTitle", defaultValue: "Pay All Loans"),
            isSaveDisabled: selectedSourceAccountId.isEmpty || activeLoans.isEmpty,
            hasChanges: baseline.isChanged(fields),
            wrapInForm: false,
            onSave: { savePayAll() },
            onCancel: { dismiss() }
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    // Loans + Total in one card
                    FormSection(header: String(localized: "loan.payAllLoans", defaultValue: "Loans")) {
                        ForEach(activeLoans) { loan in
                            if let loanInfo = loan.loanInfo {
                                UniversalRow(
                                    config: .standard,
                                    leadingIcon: .custom(source: loan.iconSource, style: .roundedLogo(size: AppIconSize.lg))
                                ) {
                                    VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                                        Text(loan.name)
                                            .font(AppTypography.body)
                                            .foregroundStyle(AppColors.Text.primary)
                                        Text(loanInfo.bankName)
                                            .font(AppTypography.caption)
                                            .foregroundStyle(AppColors.Text.secondary)
                                    }
                                } trailing: {
                                    FormTextField(
                                        text: Binding(
                                            get: {
                                                amountOverrides[loan.id]
                                                    ?? AmountInputFormatting.bindingString(for: defaultAmount(for: loan))
                                            },
                                            set: { amountOverrides[loan.id] = $0 }
                                        ),
                                        placeholder: String(localized: "loan.amountPlaceholder", defaultValue: "Amount"),
                                        style: .inline,
                                        keyboardType: .decimalPad
                                    )
                                }
                            }
                        }

                        UniversalRow(
                            leadingIcon: .sfSymbol("sum", color: AppColors.accent, size: AppIconSize.lg),
                            title: String(localized: "loan.payAllTotal", defaultValue: "Total")
                        ) {
                            FormattedAmountText(
                                amount: NSDecimalNumber(decimal: totalPayment).doubleValue,
                                currency: currency,
                                fontSize: AppTypography.bodySmall,
                                color: AppColors.Text.primary
                            )
                        }
                    }

                    // Source account + Date in one card
                    FormSection(header: String(localized: "loan.paymentSection", defaultValue: "Payment")) {
                        if availableAccounts.isEmpty {
                            UniversalRow(
                                leadingIcon: .sfSymbol("building.columns", color: AppColors.accent, size: AppIconSize.lg),
                                title: String(localized: "loan.sourceAccount", defaultValue: "From account")
                            ) {
                                Text(String(localized: "loan.noSourceAccounts", defaultValue: "No accounts"))
                                    .font(AppTypography.bodySmall)
                                    .foregroundStyle(AppColors.Text.secondary)
                            }
                        } else {
                            UniversalRow(
                                String(localized: "loan.sourceAccount", defaultValue: "From account"),
                                icon: "building.columns",
                                accessory: .menu($selectedSourceAccountId, options: availableAccounts.map { (label: $0.name, value: $0.id) })
                            )
                        }

                        UniversalRow(
                            String(localized: "loan.date", defaultValue: "Date"),
                            icon: "calendar",
                            accessory: .date($paymentDate, through: Date())
                        )
                    }
                }
                .padding(AppSpacing.lg)
            }
        }
        .onAppear {
            if selectedSourceAccountId.isEmpty, let first = availableAccounts.first {
                selectedSourceAccountId = first.id
            }
            baseline.set(fields)
        }
    }

    // MARK: - Actions

    private func savePayAll() {
        let dateStr = DateFormatters.dateFormatter.string(from: paymentDate)
        var resolvedAmounts: [String: Decimal] = [:]
        for loan in activeLoans {
            resolvedAmounts[loan.id] = parsedAmount(for: loan)
        }
        onPayAll(resolvedAmounts, selectedSourceAccountId, dateStr)
        HapticManager.success()
        dismiss()
    }
}

// MARK: - Previews

#Preview("Pay All Loans") {
    let loan1 = Account(
        id: "loan-1",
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

    let loan2 = Account(
        id: "loan-2",
        name: "Phone Installment",
        currency: "KZT",
        loanInfo: LoanInfo(
            bankName: "Kaspi Bank",
            loanType: .installment,
            originalPrincipal: 450_000,
            remainingPrincipal: 300_000,
            termMonths: 12,
            startDate: "2025-09-01",
            paymentDay: 5,
            paymentsMade: 4
        ),
        initialBalance: 450_000
    )

    let sourceAccount = Account(
        id: "source-1",
        name: "Kaspi Gold",
        currency: "KZT",
        initialBalance: 500_000
    )

    LoanPayAllView(
        activeLoans: [loan1, loan2],
        availableAccounts: [sourceAccount],
        currency: "KZT",
        onPayAll: { _, _, _ in }
    )
}
