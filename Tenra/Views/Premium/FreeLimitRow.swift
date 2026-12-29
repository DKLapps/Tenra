//
//  FreeLimitRow.swift
//  Tenra
//
//  The row under a list whose free places are taken (docs/domains/premium.md, "Free limits"):
//  how many are free and that Tenra Pro lifts it, before "+" opens the paywall. Nothing for Pro,
//  or while there is still room.
//

import SwiftUI

struct FreeLimitRow: View {
    let limit: FreeLimit
    /// How many take a place now.
    let kept: Int
    /// The list's own "+": it opens the paywall of its gate.
    let action: () -> Void

    /// The singleton rather than `@Environment`, as in PaywallSheet: previews need not carry it.
    private let premium = PremiumManager.shared

    init(_ limit: FreeLimit, kept: Int, action: @escaping () -> Void) {
        self.limit = limit
        self.kept = kept
        self.action = action
    }

    var body: some View {
        if !limit.allowsAnother(kept: kept, isPro: premium.isPro) {
            FormSection {
                UniversalRow(
                    title,
                    icon: "crown.fill",
                    value: "Tenra Pro",
                    hint: hint,
                    accessory: .action(action)
                )
            }
            .accessibilityIdentifier("free.limit.row")
        }
    }

    /// How many are free; above the limit, that what is kept stays.
    private var hint: String {
        let free = String(format: String(localized: "free.limit.hint"), limit.count)
        return kept > limit.count ? free + "\n" + String(localized: "free.limit.kept") : free
    }

    private var title: String {
        switch limit {
        case .accounts: String(localized: "free.limit.accounts")
        case .deposits: String(localized: "free.limit.deposits")
        case .loans: String(localized: "free.limit.loans")
        case .debts: String(localized: "free.limit.debts")
        case .assets: String(localized: "free.limit.assets")
        }
    }
}
