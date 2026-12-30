//
//  AttentionItem.swift
//  Tenra
//
//  "Worth a look" on Analytics (docs/domains/insights.md §The screen): at most three things that
//  ask for a decision, each with the figures behind it. Made of the pass's insights, so the push,
//  Ten's message and the card name the same amounts; what only informs is in the list of figures.
//

import SwiftUI

struct AttentionItem: Identifiable, Equatable {
    /// In the order they matter.
    enum Kind: Int, CaseIterable {
        /// A limit is passed.
        case overLimit
        /// A category took far more than usual by this day of the month.
        case aboveUsual
        /// A subscription charges more.
        case priceUp
        /// A limit will not last at this pace.
        case limitAtRisk
        /// A category grows month after month.
        case rising
        /// A merchant's average check grew.
        case checkUp
    }

    /// What its button opens; nothing changes until the person saves.
    enum Action: Equatable {
        /// The category's form, with a limit to start from.
        case setLimit(categoryId: String)
        case changeLimit(categoryId: String)
        case openSubscription(seriesId: String)

        var title: String {
            switch self {
            case .setLimit:         String(localized: "analytics.attention.setLimit")
            case .changeLimit:      String(localized: "analytics.attention.changeLimit")
            case .openSubscription: String(localized: "analytics.attention.openSubscription")
            }
        }
    }

    let kind: Kind
    /// The category's name (or synthetic key), the series' id or the merchant's key.
    let subject: String
    let name: String
    let icon: IconSource?
    /// The category's colour; nil for a logo.
    let tint: Color?
    /// What it is now, and what it is compared with: the limit, last month by the same day, the old
    /// price, the earlier check.
    let now: Double
    let before: Double
    /// The third figure of its text: where the limit's period ends at this pace, a price's year.
    var further: Double? = nil
    let currency: String
    /// The first day of the period it speaks of: a limit's, or the month; nil without one.
    var periodStart: Date? = nil
    var action: Action? = nil
    /// Its insight, which a tap opens for a price and a check; a category opens its own page.
    let insight: Insight

    var id: String { "\(kind)-\(subject)" }

    // MARK: - Words

    /// "Cafe: 18 100 ₸ more". `money` writes an amount, or its dots while amounts are hidden.
    func title(_ money: (Double, String) -> String) -> String {
        let change = money(abs(now - before), currency)
        switch kind {
        case .overLimit:   return String(format: String(localized: "analytics.attention.over.title"), name, change)
        case .aboveUsual:  return String(format: String(localized: "analytics.attention.above.title"), name, change)
        case .priceUp:     return String(format: String(localized: "analytics.attention.price.title"), name, change)
        case .limitAtRisk: return String(format: String(localized: "analytics.attention.risk.title"), name)
        case .rising:      return insight.subtitle
        case .checkUp:     return String(format: String(localized: "analytics.attention.check.title"), name, change)
        }
    }

    func text(_ money: (Double, String) -> String) -> String {
        let (now, before) = (money(now, currency), money(before, currency))
        switch kind {
        case .overLimit:
            return String(format: String(localized: "analytics.attention.over.text"), now, before)
        case .aboveUsual:
            return String(format: String(localized: "analytics.attention.above.text"), now, before)
        case .priceUp:
            guard let further else { return insight.trend?.comparisonPeriod ?? "" }
            return String(format: String(localized: "analytics.attention.price.text"), now, money(further, currency))
        case .limitAtRisk:
            return String(format: String(localized: "analytics.attention.risk.text"), now, before, money(further ?? 0, currency))
        case .rising:
            return String(format: String(localized: "analytics.attention.rising.text"), before, now)
        case .checkUp:
            return String(format: String(localized: "analytics.attention.check.text"), now, before)
        }
    }

    // MARK: - Choosing

    static let limit = 3

    /// The things worth a look now, the most pressing first; a category is named once.
    static func items(
        from insights: [Insight],
        categories: [CustomCategory],
        series: [RecurringSeries],
        baseCurrency: String,
        limit: Int = limit,
        now: Date = Date(),
        isHidden: (AttentionItem) -> Bool = { _ in false }
    ) -> [AttentionItem] {
        let month = Calendar.current.dateInterval(of: .month, for: now)?.start
        // A limit is the category's own: loan payments and interest have none.
        let limitAction: (String) -> Action? = { name in
            guard let category = categories.first(where: { $0.name == name && $0.type == .expense }) else { return nil }
            return (category.budgetAmount ?? 0) > 0 ? .changeLimit(categoryId: category.id) : .setLimit(categoryId: category.id)
        }
        var found: [AttentionItem] = []
        for insight in insights {
            switch insight.type {
            case .budgetOverspend, .projectedOverspend:
                guard case .budgetProgressList(let budgets)? = insight.detailData else { continue }
                for budget in budgets where budget.isOverBudget == (insight.type == .budgetOverspend) {
                    found.append(AttentionItem(
                        kind: budget.isOverBudget ? .overLimit : .limitAtRisk,
                        subject: budget.categoryName, name: budget.categoryName,
                        icon: budget.iconSource, tint: budget.color,
                        now: budget.spent, before: budget.budgetAmount, further: budget.projectedSpend,
                        currency: baseCurrency,
                        periodStart: categories.first { $0.name == budget.categoryName }
                            .map { CategoryBudgetService.periodStart(of: $0, now: now) },
                        action: limitAction(budget.categoryName), insight: insight
                    ))
                }
            case .spendingSpike, .categoryTrend:
                guard let subject = insight.subject else { continue }
                let style = style(ofCategory: subject.key, in: categories)
                found.append(AttentionItem(
                    kind: insight.type == .spendingSpike ? .aboveUsual : .rising,
                    subject: subject.key, name: InsightsService.categoryLabel(for: subject.key),
                    icon: style.icon, tint: style.tint,
                    now: insight.metric.value, before: subject.before,
                    currency: baseCurrency, periodStart: month, action: limitAction(subject.key), insight: insight
                ))
            case .subscriptionPriceIncrease:
                guard let subject = insight.subject else { continue }
                let payment = series.first { $0.id == subject.key }
                let logo: IconSource? = if case .brandService? = payment?.iconSource { payment?.iconSource } else { nil }
                found.append(AttentionItem(
                    kind: .priceUp, subject: subject.key, name: insight.subtitle,
                    icon: logo ?? .sfSymbol("repeat"), tint: logo == nil ? AppColors.accent : nil,
                    now: insight.metric.value, before: subject.before, further: subject.perYear,
                    currency: insight.metric.currency ?? baseCurrency,
                    action: payment?.isSubscription == true ? .openSubscription(seriesId: subject.key) : nil, insight: insight
                ))
            case .averageCheckGrowth:
                guard let subject = insight.subject else { continue }
                found.append(AttentionItem(
                    kind: .checkUp, subject: subject.key, name: insight.subtitle,
                    icon: .sfSymbol("receipt"), tint: AppColors.accent,
                    now: insight.metric.value, before: subject.before,
                    currency: baseCurrency, insight: insight
                ))
            default:
                continue
            }
        }
        var named: Set<String> = []
        // Stable: insights of one kind come with the largest first.
        return found.enumerated()
            .sorted { ($0.element.kind.rawValue, $0.offset) < ($1.element.kind.rawValue, $1.offset) }
            .map(\.element)
            .filter { !isHidden($0) && named.insert($0.subject).inserted }
            .prefix(limit)
            .map { $0 }
    }

    /// A limit to start from: what the category takes in an ordinary month, over the last three full
    /// ones, rounded up to two figures (47 300 → 48 000); nil without a full month.
    static func suggestedLimit(
        forCategory name: String, transactions: [Transaction], baseCurrency: String,
        rates: RateSnapshot, now: Date = Date(), calendar: Calendar = .current
    ) -> Double? {
        guard let month = calendar.dateInterval(of: .month, for: now),
              let earliest = calendar.date(byAdding: .month, value: -3, to: month.start) else { return nil }
        let (from, to) = (FastDateParser.string(from: earliest), FastDateParser.string(from: month.start))
        var months: Set<Substring> = []
        var total = 0.0
        for tx in transactions where tx.type == .expense && !tx.isOneOff && tx.category == name && tx.date >= from && tx.date < to {
            months.insert(tx.date.prefix(7))
            total += InsightsService.resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount
        }
        guard !months.isEmpty, total > 0 else { return nil }
        let average = total / Double(months.count)
        let step = pow(10, max(0, floor(log10(average)) - 1))
        return (average / step).rounded(.up) * step
    }

    /// A category's symbol and colour, the system ones for loan payments and interest.
    static func style(ofCategory key: String, in categories: [CustomCategory]) -> (icon: IconSource?, tint: Color) {
        if let category = categories.first(where: { $0.name == key }) {
            return (category.iconSource, Color(hex: category.colorHex))
        }
        let synthetic = InsightsService.syntheticCategoryStyle(for: key)
        return (synthetic?.icon ?? .sfSymbol("tag.fill"), synthetic?.color ?? AppColors.accent)
    }
}
