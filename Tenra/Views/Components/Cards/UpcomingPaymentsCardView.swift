//
//  UpcomingPaymentsCardView.swift
//  Tenra
//
//  The "Upcoming payments" card in Finances (UpcomingPaymentsPlan): what will be charged until
//  the end of the month (or in the next seven days), how many payments, and their icons on the
//  shelf like every Finances card. FinancesView shows it only while something is due.
//

import SwiftUI

struct UpcomingPaymentsCardView: View {
    let plan: UpcomingPaymentsPlan.Value

    var body: some View {
        FinanceCard(
            title: String(localized: "upcomingPayments.title"),
            isEmpty: plan.items.isEmpty,
            emptyTitle: String(localized: "upcomingPayments.empty"),
            subtitle: "\(plan.periodTitle), \(plan.countText)"
        ) {
            RedactableAmount(amount: plan.total, currency: plan.currency, isLoading: false)
        } trailing: {
            PackedCircleIcons(
                items: plan.items.map { item in
                    PackedCircleItem(id: item.id, iconSource: item.payment.iconSource, amount: item.payment.amount)
                },
                style: .shelf
            )
        }
    }
}

extension UpcomingPaymentsPlan.Value {
    /// "Until the end of the month" / "Next 7 days".
    var periodTitle: String {
        isMonthEnd
            ? String(localized: "upcomingPayments.untilMonthEnd")
            : String(localized: "upcomingPayments.nextWeek")
    }

    /// "4 payments".
    var countText: String {
        String(format: NSLocalizedString("upcomingPayments.count", comment: "Count with plural forms in Localizable.stringsdict"), items.count)
    }
}

#Preview("Upcoming payments card") {
    UpcomingPaymentsCardView(plan: UpcomingPaymentsPlan.Value(
        items: [
            .init(payment: UpcomingPayment(id: "1", title: "Netflix", iconSource: .brandService("netflix.com"),
                                           amount: 4_990, currency: "KZT", date: Date()), target: nil),
            .init(payment: UpcomingPayment(id: "2", title: "Car loan", iconSource: .brandService("halykbank.kz"),
                                           amount: 145_000, currency: "KZT", date: Date()), target: nil),
        ],
        total: 149_990, currency: "KZT", isMonthEnd: true, missingRates: []
    ))
    .screenPadding()
}
