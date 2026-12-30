//
//  SettingsAutoCaptureView.swift
//  Tenra
//
//  Settings › Automatic recording: the payments that record themselves. What Tenra guessed and
//  nobody looked at yet (WalletReviewView), the guides to the two automations in the Shortcuts
//  app (Apple Pay; from iOS 27 a bank's notifications), and what was remembered from the
//  payments: the merchants' categories and the cards' accounts.
//

import SwiftUI

struct SettingsAutoCaptureView: View {
    let transactionsViewModel: TransactionsViewModel
    let categoriesViewModel: CategoriesViewModel
    let accountsViewModel: AccountsViewModel
    let transactionStore: TransactionStore

    @State private var captures = WalletCaptureStore.shared
    @State private var merchants = MerchantCategoryMemory.shared
    @State private var cards = CardAccountMemory.shared

    var body: some View {
        let activity = captures.activity()
        SettingsPage(title: String(localized: "settings.autocapture.title")) {
            FormSection {
                SettingsCountRow(
                    title: String(localized: "settings.autocapture.review"),
                    icon: "checkmark.circle",
                    hint: String(localized: "settings.autocapture.review.hint"),
                    count: WalletReviewQueue(captures: captures, store: transactionStore).count
                ) {
                    WalletReviewView(
                        transactionsViewModel: transactionsViewModel,
                        categoriesViewModel: categoriesViewModel,
                        accountsViewModel: accountsViewModel
                    )
                }
                .accessibilityIdentifier("settings.wallet.toReview")
            }

            FormSection(
                header: String(localized: "settings.autocapture.sources"),
                footer: String(localized: "settings.autocapture.sources.footer")
            ) {
                UniversalRow(
                    String(localized: "settings.autocapture.applePay"),
                    icon: "wallet.pass",
                    value: activity.applePayLast30Days > 0 ? String(localized: "settings.autocapture.working") : nil,
                    accessory: .navigation { WalletSetupGuideView() }
                )
                // The notification trigger exists from iOS 27 (docs/domains/intents.md §7).
                if BankNotificationGuideView.isAvailable {
                    UniversalRow(
                        String(localized: "settings.autocapture.bank"),
                        icon: "bell.badge",
                        value: activity.notificationsLast30Days > 0 ? String(localized: "settings.autocapture.working") : nil,
                        accessory: .navigation { BankNotificationGuideView() }
                    )
                }
            }

            FormSection(header: String(localized: "settings.autocapture.memory")) {
                UniversalRow(
                    String(localized: "settings.merchants.title"),
                    icon: "storefront",
                    value: merchants.merchants.isEmpty ? nil : "\(merchants.merchants.count)",
                    accessory: .navigation {
                        MerchantCategoriesView(
                            transactionsViewModel: transactionsViewModel,
                            categoriesViewModel: categoriesViewModel,
                            accountsViewModel: accountsViewModel
                        )
                    }
                )
                .accessibilityIdentifier("settings.wallet.merchants")

                UniversalRow(
                    String(localized: "settings.cards.title"),
                    icon: "creditcard",
                    value: cards.cards.isEmpty ? nil : "\(cards.cards.count)",
                    accessory: .navigation { WalletCardsView(accountsViewModel: accountsViewModel) }
                )
            }
        }
    }
}

#Preview {
    let coordinator = AppCoordinator()
    NavigationStack {
        SettingsAutoCaptureView(
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            transactionStore: coordinator.transactionStore
        )
    }
    .environment(coordinator.transactionStore)
}
