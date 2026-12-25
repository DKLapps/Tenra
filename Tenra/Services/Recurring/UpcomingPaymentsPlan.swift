//
//  UpcomingPaymentsPlan.swift
//  Tenra
//
//  What will be charged soon, for the "Upcoming payments" screen and its card in Finances:
//  subscriptions, recurring payments, loan payments and planned expenses in one list. The
//  payments and their amounts are FinanceToolkit.forecast's, the ones "For today" sets aside
//  and Ten counts, so the three never disagree on a payment. Here: how far the list looks, each
//  payment's caption and icon, and where a tap on it leads. Unlike "For today", every account
//  counts, not only the everyday ones: a subscription paid from a savings account is due too.
//

import Foundation

enum UpcomingPaymentsPlan {
    /// Where a tap on a payment leads.
    enum Target: Hashable {
        case subscription(String) // series id
        case loan(String)         // account id
        case category(String)     // category id
    }

    struct Item: Identifiable, Equatable {
        let payment: UpcomingPayment
        let target: Target?
        var id: String { payment.id }
    }

    struct Value: Equatable {
        let items: [Item]
        /// The sum of `items`, in `currency` (the base one, as each payment's amount).
        let total: Double
        let currency: String
        /// Through the last day of this month; otherwise the next seven days.
        let isMonthEnd: Bool
        /// Currencies with no rate yet: their payments are not in `items` (the screen says so).
        let missingRates: [String]
    }

    /// The days the list always covers, today included: the strip of days over it.
    static let minimumDays = 7

    /// The first day the list no longer covers: the 1st of next month, or a week from today when
    /// the month ends sooner, so the last days of a month do not show an empty screen. Pure.
    static func horizon(today: Date, calendar: Calendar) -> (until: Date, isMonthEnd: Bool)? {
        let start = calendar.startOfDay(for: today)
        guard let month = calendar.dateInterval(of: .month, for: start),
              let week = calendar.date(byAdding: .day, value: minimumDays, to: start) else { return nil }
        return month.end >= week ? (month.end, true) : (week, false)
    }

    @MainActor
    static func value(store: TransactionStore, now: Date = Date()) async -> Value? {
        let calendar = FastDateParser.calendar
        guard let horizon = horizon(today: now, calendar: calendar) else { return nil }
        let toolkit = FinanceToolkit(store: store, now: { now })
        let accountIds = store.accounts.filter { !$0.isLoan }.map(\.id)
        guard let forecast = try? await toolkit.forecast(
            until: FastDateParser.string(from: horizon.until),
            accountIds: accountIds
        ) else { return nil }

        let seriesById = Dictionary(store.recurringSeries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let accountsById = Dictionary(store.accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var paymentsOfLoan: [String: Int] = [:]
        let items = forecast.outflows.enumerated().compactMap { index, outflow -> Item? in
            guard let date = FastDateParser.date(from: outflow.date) else { return nil }
            let caption: String?
            let icon: IconSource
            let target: Target?
            if let loan = outflow.loanAccountId.flatMap({ accountsById[$0] }) {
                let number = paymentsOfLoan[loan.id, default: 0]
                paymentsOfLoan[loan.id] = number + 1
                caption = loan.loanInfo.flatMap { loanCaption(paymentsMade: $0.paymentsMade + number, of: $0.termMonths) }
                icon = loan.iconSource ?? categoryIcon(TransactionType.loanPaymentCategoryName, type: .loanPayment, store: store)
                target = .loan(loan.id)
            } else if let series = outflow.seriesId.flatMap({ seriesById[$0] }) {
                caption = seriesCaption(
                    isSubscription: series.isSubscription,
                    account: series.accountId.flatMap { accountsById[$0]?.name }
                )
                icon = series.iconSource ?? categoryIcon(series.category, type: .expense, store: store)
                target = series.isSubscription ? .subscription(series.id) : categoryTarget(series.category, store: store)
            } else {
                let category = outflow.category ?? ""
                caption = String(localized: "analytics.planned")
                icon = categoryIcon(category, type: .expense, store: store)
                target = categoryTarget(category, store: store)
            }
            return Item(
                payment: UpcomingPayment(
                    id: "\(index)-\(outflow.seriesId ?? outflow.loanAccountId ?? outflow.label)",
                    title: outflow.label,
                    caption: caption,
                    iconSource: icon,
                    amount: outflow.amount,
                    currency: forecast.currency,
                    date: date
                ),
                target: target
            )
        }
        return Value(
            items: items,
            total: forecast.outflowTotal,
            currency: forecast.currency,
            isMonthEnd: horizon.isMonthEnd,
            missingRates: forecast.missingRates.sorted()
        )
    }

    // MARK: - Captions and icons

    /// "Subscription, Kaspi Gold" / "Recurring payment".
    private static func seriesCaption(isSubscription: Bool, account: String?) -> String {
        let kind = isSubscription
            ? String(localized: "upcomingPayments.subscription")
            : String(localized: "upcomingPayments.recurring")
        guard let account, !account.isEmpty else { return kind }
        return "\(kind), \(account)"
    }

    /// "Payment 14 of 48"; nil past the loan's term, where the count says nothing.
    static func loanCaption(paymentsMade: Int, of term: Int) -> String? {
        guard paymentsMade >= 0, paymentsMade < term else { return nil }
        return String(format: String(localized: "upcomingPayments.loanPayment"), paymentsMade + 1, term)
    }

    /// The expense category of this name; nil when there is none (deleted, never made).
    @MainActor
    private static func categoryTarget(_ name: String, store: TransactionStore) -> Target? {
        store.categories.first { $0.name == name && $0.type == .expense }.map { .category($0.id) }
    }

    @MainActor
    private static func categoryIcon(_ category: String, type: TransactionType, store: TransactionStore) -> IconSource {
        .sfSymbol(CategoryStyleHelper.cached(category: category, type: type, customCategories: store.categories).iconName)
    }
}

/// Everything the list depends on (CLAUDE.md, red flag 12), the key of the views' `.task(id:)`:
/// the history (planned expenses, loan payments), the accounts, the series, the categories'
/// kinds and icons, the rates, the base currency and the day.
struct UpcomingPaymentsTrigger: Equatable {
    let txVersion: Int
    let accountsVersion: Int
    let series: [RecurringSeries]
    let categoriesVersion: Int
    let ratesVersion: Int
    let baseCurrency: String
    let day: Date
    let isReady: Bool

    @MainActor
    init(coordinator: AppCoordinator) {
        let store = coordinator.transactionStore
        // Both versions are @ObservationIgnored: touch the observable arrays so `body` re-runs.
        _ = store.transactions.count
        _ = store.accounts.count
        txVersion = store.mutationVersion
        accountsVersion = store.accountsMutationVersion
        series = store.recurringSeries
        categoriesVersion = store.categoriesMutationVersion
        ratesVersion = store.currencyRatesVersion
        baseCurrency = coordinator.transactionsViewModel.appSettings.baseCurrency
        day = Calendar.current.startOfDay(for: Date())
        isReady = coordinator.isFullyInitialized && !store.isImporting
    }
}
