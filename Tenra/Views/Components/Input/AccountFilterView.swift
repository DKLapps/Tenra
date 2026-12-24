//
//  AccountFilterView.swift
//  Tenra
//
//  Account filter sheet for HistoryView
//

import SwiftUI

struct AccountFilterView: View {
    let accounts: [Account]
    @Binding var selectedAccountId: String?
    let balanceCoordinator: BalanceCoordinator?

    @Environment(\.dismiss) var dismiss

    private var sortedAccounts: [Account] {
        accounts.sortedByOrder()
    }

    private var regularAccounts: [Account] {
        sortedAccounts.filter { !$0.isDeposit && !$0.isLoan }
    }

    private var depositAccounts: [Account] {
        sortedAccounts.filter { $0.isDeposit }
    }

    private var loanAccounts: [Account] {
        sortedAccounts.filter { $0.isLoan }
    }

    var body: some View {
        NavigationStack {
            // DesignKit 8.0.0: glass sections on the page (a List before).
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    FormSection {
                        UniversalRow(
                            String(localized: "filter.allAccounts"),
                            accessory: .checkmark(isSelected: selectedAccountId == nil) {
                                selectedAccountId = nil
                                dismiss()
                            }
                        )
                    }

                    if !regularAccounts.isEmpty {
                        accountSection(
                            title: String(localized: "account.type.regular", defaultValue: "Счета"),
                            accounts: regularAccounts
                        )
                    }

                    if !depositAccounts.isEmpty {
                        accountSection(
                            title: String(localized: "account.type.deposit", defaultValue: "Депозиты"),
                            accounts: depositAccounts
                        )
                    }

                    if !loanAccounts.isEmpty {
                        accountSection(
                            title: String(localized: "account.type.loan", defaultValue: "Кредиты"),
                            accounts: loanAccounts
                        )
                    }
                }
                .screenPadding()
                .padding(.vertical, AppSpacing.md)
            }
            .navigationTitle(String(localized: "filter.accounts", defaultValue: "Счета"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        HapticManager.light()
                        dismiss()
                    } label: {
                        Image(symbol: "xmark")
                    }
                }
            }
        }
        .softScrollEdges()
    }

    // MARK: - Account Section

    private func accountSection(title: String, accounts: [Account]) -> some View {
        AccountChoiceSection(
            title: title,
            accounts: accounts,
            selectedAccountId: selectedAccountId,
            balanceCoordinator: balanceCoordinator
        ) { account in
            selectedAccountId = account.id
            dismiss()
        }
    }
}

#Preview {
    AccountFilterView(
        accounts: [
            Account(id: "acc-1", name: "Kaspi Gold", currency: "KZT",
                    iconSource: .sfSymbol("creditcard.fill"), balance: 125_400),
            Account(id: "acc-2", name: "Halyk Bank", currency: "KZT",
                    iconSource: .sfSymbol("building.columns"), balance: 48_900),
        ],
        selectedAccountId: .constant(nil),
        balanceCoordinator: nil
    )
}
