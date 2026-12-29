//
//  AccountRadioButton.swift
//  Tenra
//
//  Account option of a picker. Adapter over DesignKit's `SelectableBalanceCard`: reading the
//  balance from BalanceCoordinator stays here.
//

import SwiftUI

struct AccountRadioButton: View {
    let account: Account
    let isSelected: Bool
    let onTap: () -> Void
    let balanceCoordinator: BalanceCoordinator
    /// What the balance becomes, from the balance now; nil while there is nothing to show.
    var newBalance: (Double) -> Double? = { _ in nil }

    @Environment(\.amountsHidden) private var amountsHidden

    private var balance: Double {
        balanceCoordinator.balances[account.id] ?? 0
    }
    
    var body: some View {
        // Hidden amounts have nothing to compare.
        let after = isSelected && !amountsHidden ? newBalance(balance) : nil
        SelectableBalanceCard(
            iconSource: account.iconSource,
            title: account.name,
            amount: balance,
            currency: account.currency,
            newAmount: after,
            isSelected: isSelected,
            action: onTap
        )
        // The card reads two amounts; this says which one is left.
        .accessibilityHint(after.map { spoken($0) } ?? "")
    }

    private func spoken(_ after: Double) -> String {
        String(
            format: String(localized: "transfer.remaining"),
            account.name,
            Formatting.formatCurrencySmart(after, currency: account.currency)
        )
    }
}

#Preview {
    let coordinator = AppCoordinator()

    HStack {
        AccountRadioButton(
            account: Account(name: "Main Account", currency: "USD", iconSource: nil, initialBalance: 1000),
            isSelected: false,
            onTap: {},
            balanceCoordinator: coordinator.balanceCoordinator
        )
        AccountRadioButton(
            account: Account(name: "Savings", currency: "USD", iconSource: nil, initialBalance: 5000),
            isSelected: true,
            onTap: {},
            balanceCoordinator: coordinator.balanceCoordinator
        )
    }
    .padding()
}
