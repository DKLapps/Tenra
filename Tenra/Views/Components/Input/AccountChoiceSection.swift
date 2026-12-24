//
//  AccountChoiceSection.swift
//  Tenra
//
//  Accounts to pick one from, with their balances and a check on the current one: the history's
//  filter and the ends of a transfer.
//

import SwiftUI

struct AccountChoiceSection: View {
    let title: String?
    let accounts: [Account]
    let selectedAccountId: String?
    let balanceCoordinator: BalanceCoordinator?
    let onSelect: (Account) -> Void

    @Environment(\.amountsHidden) private var amountsHidden

    var body: some View {
        FormSection(header: title) {
            ForEach(accounts) { account in
                let balance = balanceCoordinator?.balances[account.id] ?? 0

                UniversalRow(
                    account.name,
                    leadingIcon: iconConfig(for: account),
                    value: amountsHidden
                        ? Formatting.hiddenAmount(currency: account.currency)
                        : Formatting.formatCurrencySmart(balance, currency: account.currency),
                    accessory: .checkmark(isSelected: selectedAccountId == account.id) {
                        onSelect(account)
                    }
                )
            }
        }
    }

    // MARK: - Account Icon

    /// Plated like the rest of the app. A logo fills its circle, as in the account rows
    /// (`Icon(source:size:)`). An SF Symbol, which the account rows draw in the accent,
    /// sits on a pale accent circle, the category-row plate: the account rows' `bgCard`
    /// plate is the colour of this sheet's grouped rows in dark mode and would vanish. No
    /// icon: the placeholder on a neutral plate. 44 pt (`Tile.sm`), the accounts list's size:
    /// from 44 pt an `Icon` is a tile and keeps its plate (DesignKit 7.0.0).
    private func iconConfig(for account: Account) -> IconConfig {
        let style: IconStyle
        switch account.iconSource {
        case .brandService:
            style = .serviceLogo(size: AppIconSize.Tile.sm)
        case .sfSymbol:
            style = .circle(
                size: AppIconSize.Tile.sm,
                tint: .monochrome(AppColors.accent),
                backgroundColor: AppColors.pale(AppColors.accent)
            )
        case .none:
            style = .circle(
                size: AppIconSize.Tile.sm,
                tint: .monochrome(AppColors.Text.secondary),
                backgroundColor: AppColors.Status.neutralPale
            )
        }
        return .custom(source: account.iconSource, style: style)
    }
}

