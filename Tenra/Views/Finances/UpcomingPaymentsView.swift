//
//  UpcomingPaymentsView.swift
//  Tenra
//
//  "Upcoming payments": subscriptions, recurring payments, loan payments and planned expenses
//  until the end of the month (or for the next seven days when it ends sooner), day by day
//  (DesignKit's `UpcomingPayments`). A tap opens the subscription, the loan, or the category of
//  a planned expense. Opened from the card in Finances and from "For today" in Analytics. The
//  list itself: UpcomingPaymentsPlan.
//

import SwiftUI

struct UpcomingPaymentsView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(TimeFilterManager.self) private var timeFilterManager

    @State private var plan: UpcomingPaymentsPlan.Value?
    @State private var opened: UpcomingPaymentsPlan.Target?

    private var store: TransactionStore { coordinator.transactionStore }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                if let plan {
                    if plan.items.isEmpty {
                        EmptyState(
                            icon: "calendar",
                            title: String(localized: "upcomingPayments.empty"),
                            description: String(localized: "upcomingPayments.includes")
                        )
                    } else {
                        content(plan)
                    }
                } else {
                    HeroSectionSkeleton(showsIcon: false)
                    UpcomingPaymentsSkeleton()
                        .screenPadding()
                }
            }
            .padding(.vertical, AppSpacing.md)
        }
        .navigationTitle(String(localized: "upcomingPayments.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: UpcomingPaymentsTrigger(coordinator: coordinator)) {
            guard coordinator.isFullyInitialized, !store.isImporting else { return }
            let computed = await UpcomingPaymentsPlan.value(store: store)
            guard !Task.isCancelled else { return }
            withAnimation(AppAnimation.smooth) { plan = computed ?? plan }
        }
        .navigationDestination(item: $opened) { target in
            destination(target)
                .environment(timeFilterManager)
        }
    }

    @ViewBuilder
    private func content(_ plan: UpcomingPaymentsPlan.Value) -> some View {
        HeroSection(
            icon: nil,
            title: plan.periodTitle,
            showsIcon: false,
            primaryAmount: plan.total,
            primaryCurrency: plan.currency,
            primaryAmountColor: AppColors.Text.primary,
            subtitle: plan.countText
        )
        .screenPadding()

        // Payments in a currency with no rate yet are not on the list: said, not hidden.
        if !plan.missingRates.isEmpty {
            InlineStatusText(
                message: String(
                    format: String(localized: "allowance.detail.missingRates"),
                    plan.missingRates.joined(separator: ", ")
                ),
                type: .warning
            )
            .screenPadding()
        }

        UpcomingPayments(plan.items.map(\.payment)) { payment in
            guard let target = plan.items.first(where: { $0.id == payment.id })?.target else { return }
            HapticManager.light()
            opened = target
        }
        .screenPadding()
        .accessibilityIdentifier("upcomingPayments.list")
    }

    @ViewBuilder
    private func destination(_ target: UpcomingPaymentsPlan.Target) -> some View {
        switch target {
        case .subscription(let seriesId):
            if let subscription = store.seriesById[seriesId] {
                SubscriptionDetailView(
                    transactionStore: store,
                    transactionsViewModel: coordinator.transactionsViewModel,
                    categoriesViewModel: coordinator.categoriesViewModel,
                    accountsViewModel: coordinator.accountsViewModel,
                    subscription: subscription
                )
            }
        case .loan(let accountId):
            LoanDetailView(
                loansViewModel: coordinator.loansViewModel,
                transactionsViewModel: coordinator.transactionsViewModel,
                balanceCoordinator: coordinator.balanceCoordinator,
                accountId: accountId
            )
        case .category(let categoryId):
            if let category = store.categoryById[categoryId] {
                CategoryDetailView(
                    transactionStore: store,
                    transactionsViewModel: coordinator.transactionsViewModel,
                    categoriesViewModel: coordinator.categoriesViewModel,
                    accountsViewModel: coordinator.accountsViewModel,
                    category: category
                )
            }
        }
    }
}

#Preview {
    let coordinator = AppCoordinator()
    NavigationStack {
        UpcomingPaymentsView()
    }
    .environment(coordinator)
    .environment(coordinator.transactionStore)
    .environment(TimeFilterManager())
}
