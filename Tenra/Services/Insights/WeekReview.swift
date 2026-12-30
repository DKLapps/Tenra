//
//  WeekReview.swift
//  Tenra
//
//  "The week in review" on Analytics (docs/domains/insights.md §The week's review): in the first days
//  of a week, up to four questions about purchases of the last one that were far above what the
//  person usually pays there. "One-off" marks the purchase (`Transaction.isOneOff`): it stays in what
//  was spent, and no pace or forecast is made of it. Pure over the pass's transactions.
//

import Foundation

nonisolated struct WeekReview: Equatable, Sendable {
    /// What a purchase is compared with: the place's other visits, else its category, else
    /// everything the person buys.
    enum Basis: Equatable, Sendable { case merchant, category, all }

    struct Visit: Equatable, Sendable {
        let day: String
        let amount: Double
    }

    struct Question: Identifiable, Equatable, Sendable {
        let transactionId: String
        /// The merchant as shown, or the category without a description.
        let name: String
        let categoryKey: String
        /// The merchant's key; empty without a description.
        let merchant: String
        let day: String
        /// In the base currency.
        let amount: Double
        let basis: Basis
        /// The middle of the purchases it is compared with, those before the week.
        let usual: Double
        /// Up to four of them before it and the purchase itself, last; empty when it is compared
        /// with everything.
        let visits: [Visit]

        var id: String { transactionId }
        /// What "it happens often" is remembered under.
        var key: String { merchant.isEmpty ? "category:" + categoryKey : merchant }
    }

    /// The first day of the week it asks about.
    let week: String
    /// The largest first, more than are asked at once: some are answered or already worth a look.
    let questions: [Question]

    // MARK: - Rules

    static let limit = 4
    /// The card is there on the first days of the new week.
    static let visibleDays = 3
    private static let historyDays = 90
    private static let minimumPurchases = 3
    private static let minimumPurchasesOverall = 10

    /// How many times the usual a purchase has to be to be asked about.
    private static func threshold(_ basis: Basis) -> Double {
        switch basis {
        case .merchant: 2
        case .category: 3
        case .all:      4
        }
    }

    /// - Parameter often: the merchants the person said "it happens often" about, with the amount
    ///   then: asked again only above it.
    static func make(
        transactions: [Transaction],
        baseCurrency: String,
        rates: RateSnapshot,
        brands: MerchantBrands = .none,
        often: [String: Double] = [:],
        now: Date = Date(),
        calendar: Calendar = AppCalendar.current
    ) -> WeekReview? {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let days = calendar.dateComponents([.day], from: thisWeek, to: calendar.startOfDay(for: now)).day,
              days < visibleDays,
              let lastWeek = calendar.date(byAdding: .day, value: -7, to: thisWeek),
              let history = calendar.date(byAdding: .day, value: -historyDays, to: thisWeek) else { return nil }
        // Stored days sort as text.
        let (from, week, end) = (
            FastDateParser.string(from: history), FastDateParser.string(from: lastWeek), FastDateParser.string(from: thisWeek)
        )

        struct Purchase {
            let tx: Transaction
            let amount: Double
            let merchant: String
            let category: String
        }
        // Descriptions repeat: each is normalized once.
        var merchantByDescription: [String: String] = [:]
        var purchases: [Purchase] = []
        for tx in transactions where tx.type == .expense && tx.date >= from && tx.date < end {
            guard tx.recurringSeriesId == nil, !tx.isOneOff else { continue }
            let described = merchantByDescription[tx.description] ?? {
                let key = CategorySuggestionService.normalizedMerchant(tx.description)
                merchantByDescription[tx.description] = key
                return key
            }()
            let merchant = brands.isEmpty ? described : brands.merchant(of: tx, described: described)
            purchases.append(Purchase(
                tx: tx,
                amount: InsightsService.resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount,
                merchant: merchant.count >= CategorySuggestionService.minimumMerchantLength ? merchant : "",
                category: InsightsService.categoryKey(for: tx)
            ))
        }
        purchases.sort { ($0.tx.date, $0.tx.createdAt, $0.tx.id) < ($1.tx.date, $1.tx.createdAt, $1.tx.id) }
        let recorded = purchases.first.flatMap { FastDateParser.date(from: $0.tx.date) }
            .flatMap { calendar.dateComponents([.day], from: $0, to: thisWeek).day } ?? 0
        guard recorded > 0 else { return nil }
        // Smaller differences change no forecast.
        let notable = purchases.reduce(0) { $0 + $1.amount } / Double(recorded) * 30 * InsightsService.riseMinimumShare

        let questions = purchases.filter { $0.tx.date >= week }.compactMap { purchase -> Question? in
            // Usual is what it was before the week: a week of repairs is not compared with itself.
            let others = purchases.filter { $0.tx.date < week }
            let atMerchant = purchase.merchant.isEmpty ? [] : others.filter { $0.merchant == purchase.merchant }
            let inCategory = others.filter { $0.category == purchase.category }
            let compared: ([Purchase], Basis) =
                if atMerchant.count >= minimumPurchases { (atMerchant, .merchant) }
                else if inCategory.count >= minimumPurchases { (inCategory, .category) }
                else { (others, .all) }
            let (group, basis) = compared
            guard basis != .all || group.count >= minimumPurchasesOverall else { return nil }
            let usual = median(group.map(\.amount))
            guard usual > 0, purchase.amount >= usual * threshold(basis), purchase.amount - usual >= notable else { return nil }

            let earlier = basis == .all ? [] : purchases.filter {
                $0.tx.id != purchase.tx.id && $0.tx.date <= purchase.tx.date
                    && (basis == .merchant ? $0.merchant == purchase.merchant : $0.category == purchase.category)
            }.suffix(4)
            let question = Question(
                transactionId: purchase.tx.id,
                name: brands.brandName(purchase.merchant)
                    ?? (purchase.merchant.isEmpty
                        ? InsightsService.categoryLabel(for: purchase.category)
                        : MerchantName.displayName(purchase.tx.description)),
                categoryKey: purchase.category,
                merchant: purchase.merchant,
                day: purchase.tx.date,
                amount: purchase.amount,
                basis: basis,
                usual: usual,
                visits: earlier.count < 2 ? [] : (earlier + [purchase]).map { Visit(day: $0.tx.date, amount: $0.amount) }
            )
            if let known = often[question.key], purchase.amount <= known * growthToAskAgain { return nil }
            return question
        }
        .sorted { ($0.amount - $0.usual, $1.id) > ($1.amount - $1.usual, $0.id) }
        return questions.isEmpty ? nil : WeekReview(week: week, questions: questions)
    }

    private static let growthToAskAgain = 1.1

    private static func median(_ amounts: [Double]) -> Double {
        let sorted = amounts.sorted()
        guard let last = sorted.indices.last else { return 0 }
        return (sorted[last / 2] + sorted[(last + 1) / 2]) / 2
    }
}
