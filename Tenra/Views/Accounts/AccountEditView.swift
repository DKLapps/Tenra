//
//  AccountEditView.swift
//  Tenra
//
//  Migrated to hero-style UI (Phase 16 - 2026-02-16)
//  Uses EditableHeroSection with inline balance and currency editing
//

import SwiftUI

struct AccountEditView: View {
    let accountsViewModel: AccountsViewModel
    let transactionsViewModel: TransactionsViewModel
    let account: Account?
    let onSave: (Account) -> Void
    let onCancel: () -> Void
    /// Optional toolbar action — when set (edit mode), shows a "Convert to deposit"
    /// button. Caller closes this sheet and opens `DepositEditView` in conversion mode.
    var onConvertToDeposit: (() -> Void)? = nil
    /// What the person told Ten about a new account: its fields start with it.
    var prefill: AgentFormPrefill? = nil

    @State private var name: String = ""
    @State private var balanceText: String = ""
    @State private var initialBalanceText: String = "" // snapshot of balanceText set on appear — detects user edits
    @State private var currency: String = "USD"
    @State private var selectedIconSource: IconSource? = nil
    @State private var includeInBalance: Bool = true
    @State private var validationError: String? = nil
    /// What the form opened with: with something changed a swipe does not close it.
    @State private var baseline = FormBaseline<[AnyHashable]>()

    private var parsedBalance: Double {
        if balanceText.isEmpty { return 0.0 }
        guard let decimal = AmountFormatter.parse(balanceText) else { return 0.0 }
        return NSDecimalNumber(decimal: decimal).doubleValue
    }

    /// True when user actually edited the balance text field (not just format→parse round-trip)
    private var balanceWasEdited: Bool {
        balanceText != initialBalanceText
    }

    /// Everything closing without saving would lose.
    private var fields: [AnyHashable] {
        [name, FormInput.number(balanceText), currency, selectedIconSource, includeInBalance]
    }

    var body: some View {
        EditSheetContainer(
            title: account == nil ? String(localized: "modal.newAccount") : String(localized: "modal.editAccount"),
            isSaveDisabled: name.isEmpty,
            hasChanges: baseline.isChanged(fields),
            wrapInForm: false,
            onSave: saveAccount,
            onCancel: onCancel
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    // Hero Section with Icon, Name, Balance, and Currency
                    EditableHeroSection(
                        iconSource: $selectedIconSource,
                        title: $name,
                        balance: $balanceText,
                        currency: $currency,
                        titlePlaceholder: String(localized: "account.namePlaceholder"),
                        config: .accountHero
                    )

                    // Include in balance toggle — when off, the account is excluded
                    // from the Finances total and from analytics, but still shows in
                    // the account list and its own detail view.
                    FormSection(header: String(localized: "account.balanceSection", defaultValue: "Balance")) {
                        UniversalRow(
                            String(localized: "account.includeInBalance", defaultValue: "Include in balance"),
                            icon: "sum",
                            hint: String(localized: "account.includeInBalanceHint", defaultValue: "Count this account in your total balance, analytics and budgets."),
                            accessory: .toggle($includeInBalance)
                        )
                    }

                    // Validation Error
                    if let error = validationError {
                        InlineStatusText(message: error, type: .error)
                            .padding(.horizontal, AppSpacing.lg)
                    }
                }
                .screenPadding()
                .padding(.top, AppSpacing.md)
            }
            .toolbar {
                // Inner toolbar merges with EditSheetContainer's xmark/checkmark toolbar.
                // Placed in the `.principal` slot area via `.topBarLeading` chain —
                // rendered next to the existing cancel button.
                if let onConvertToDeposit, account != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: onConvertToDeposit) {
                            Image(symbol: "lock.square.stack.fill")
                        }
                        .accessibilityLabel(String(localized: "account.convertToDeposit", defaultValue: "Convert to Deposit"))
                    }
                }
            }
        }
        .onAppear {
            if let account = account {
                name = account.name
                // Show current balance (not initialBalance) so user sees real value
                let formatted = AmountInputFormatting.bindingString(for: account.balance)
                balanceText = formatted
                initialBalanceText = formatted
                currency = account.currency
                selectedIconSource = account.iconSource
                includeInBalance = account.includeInBalance
            } else {
                currency = transactionsViewModel.appSettings.baseCurrency
                selectedIconSource = nil
                balanceText = ""
                if let prefill {
                    name = prefill.name ?? ""
                    if let code = prefill.currency { currency = code }
                    if let amount = prefill.amount { balanceText = AmountInputFormatting.bindingString(for: amount) }
                }
            }
            baseline.set(fields)
        }
    }

    // MARK: - Save Account

    private func saveAccount() {
        // Validate name
        guard !name.isEmpty else {
            withAnimation(AppAnimation.contentSpring) {
                validationError = String(localized: "error.accountNameRequired")
            }
            HapticManager.error()
            return
        }

        // Clear validation error
        validationError = nil

        let newAccount: Account
        if let existing = account, !balanceWasEdited {
            // Balance not edited — copy existing account and update only non-balance fields.
            // This preserves exact initialBalance and balance, preventing spurious recalculation
            // from format→parse precision loss or minus-sign stripping.
            var updated = existing
            updated.name = name
            updated.currency = currency
            updated.iconSource = selectedIconSource
            updated.includeInBalance = includeInBalance
            newAccount = updated
        } else {
            newAccount = Account(
                id: account?.id ?? UUID().uuidString,
                name: name,
                currency: currency,
                iconSource: selectedIconSource,
                shouldCalculateFromTransactions: account?.shouldCalculateFromTransactions ?? false,
                initialBalance: parsedBalance,
                order: account?.order,
                includeInBalance: includeInBalance
            )
        }

        HapticManager.success()
        onSave(newAccount)
    }
}

#Preview("Account Edit View - New") {
    let coordinator = AppCoordinator()

    AccountEditView(
        accountsViewModel: coordinator.accountsViewModel,
        transactionsViewModel: coordinator.transactionsViewModel,
        account: nil,
        onSave: { _ in },
        onCancel: {}
    )
}

#Preview("Account Edit View - Edit") {
    let coordinator = AppCoordinator()
    let sampleAccount = Account(
        id: "preview",
        name: "Test Account",
        currency: "USD",
        iconSource: .brandService("kaspi.kz"),
        initialBalance: 10000
    )

    AccountEditView(
        accountsViewModel: coordinator.accountsViewModel,
        transactionsViewModel: coordinator.transactionsViewModel,
        account: sampleAccount,
        onSave: { _ in },
        onCancel: {}
    )
}
