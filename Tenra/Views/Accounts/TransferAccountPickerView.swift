//
//  TransferAccountPickerView.swift
//  Tenra
//
//  The sheet a tap on an end of a transfer opens: the accounts and deposits with their balances,
//  a check on the current one. The other end's account is not offered.
//

import SwiftUI

struct TransferAccountPickerView: View {
    let end: AccountActionViewModel.TransferEnd
    let accounts: [Account]
    let selectedAccountId: String?
    let balanceCoordinator: BalanceCoordinator?
    let onSelect: (Account) -> Void

    @Environment(\.dismiss) private var dismiss

    private var regular: [Account] { accounts.filter { !$0.isDeposit } }
    private var deposits: [Account] { accounts.filter(\.isDeposit) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    if accounts.isEmpty {
                        Text(String(localized: "transactionForm.noAccountsForTransfer"))
                            .font(AppTypography.body)
                            .foregroundStyle(AppColors.Text.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                    if !regular.isEmpty {
                        section(title: deposits.isEmpty ? nil : String(localized: "account.type.regular"), regular)
                    }
                    if !deposits.isEmpty {
                        section(title: String(localized: "account.type.deposit"), deposits)
                    }
                }
                .screenPadding()
                .padding(.vertical, AppSpacing.md)
            }
            .navigationTitle(end == .source
                             ? String(localized: "transfer.pickFrom")
                             : String(localized: "transfer.pickTo"))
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

    private func section(title: String?, _ accounts: [Account]) -> some View {
        AccountChoiceSection(
            title: title,
            accounts: accounts,
            selectedAccountId: selectedAccountId,
            balanceCoordinator: balanceCoordinator
        ) { account in
            onSelect(account)
            dismiss()
        }
    }
}
