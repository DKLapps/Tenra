//
//  AccountWalletCard.swift
//  Tenra
//
//  An account in the colour of its logo: a card of the accounts' stack and the hero of the
//  account's screen. Adapter over DesignKit's `WalletCard`.
//

import SwiftUI

struct AccountWalletCard: View {
    let account: Account
    let balance: Double
    var layout: WalletCardLayout = .whole

    var body: some View {
        WalletCard(
            title: account.name,
            iconSource: account.iconSource ?? .sfSymbol("creditcard.fill"),
            amount: balance,
            currency: account.currency,
            caption: CurrencyInfo.find(account.currency)?.name ?? account.currency,
            layout: layout
        )
    }
}

#Preview {
    AccountWalletCard(
        account: Account(name: "Main Account", currency: "USD", iconSource: nil, initialBalance: 1000),
        balance: 1000
    )
    .frame(height: CardStackMetrics.cardHeight)
    .padding()
}
