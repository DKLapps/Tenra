//
//  CategoryBudgetService.swift
//  Tenra
//
//  Read-time service for category budget progress.
//
//  Pre-aggregated totals live in `TransactionStore.categoryAggregatesByKey`
//  (maintained incrementally by TransactionStore+CategoryIndex). At read time
//  we lookup ≤31 hashmap buckets — bounded constant work regardless of how
//  many transactions exist.
//
//  See docs/domains/categories.md for the full read/write contract.
//

import Foundation

/// The current budget period day by day (`CategoryBudgetService.budgetPace(for:)`).
struct BudgetPace: Equatable {
    /// The period's first day.
    let start: Date
    /// Days in the period.
    let days: Int
    /// The total spent by the end of each day so far, today last, in the base currency.
    let spentByDay: [Double]
    let limit: Double
}

/// Service responsible for budget calculations and period management.
struct CategoryBudgetService {

    // MARK: - Dependencies

    /// The pre-aggregation store. Required for O(1) reads — without it the
    /// service returns nil/0 (safer than silently falling back to the old
    /// O(N_tx) scan, which is what caused the original lag).
    let store: TransactionStore?

    // MARK: - Initialization

    init(store: TransactionStore? = nil) {
        self.store = store
    }

    // MARK: - Public Methods

    /// Calculate budget progress for a category.
    /// O(≤31) hashmap lookups; returns nil if the category has no budget or
    /// is not an expense category.
    func budgetProgress(for category: CustomCategory) -> BudgetProgress? {
        guard let budgetAmount = category.budgetAmount,
              budgetAmount > 0,
              category.type == .expense,
              let store = store else { return nil }

        let spent = calculateSpent(for: category, store: store)
        return BudgetProgress(budgetAmount: budgetAmount, spent: spent)
    }

    /// Calculate spent amount for a category in the current budget period.
    /// O(≤31) hashmap lookups (1 for yearly, 1 for monthly with resetDay=1,
    /// ≤7 for weekly, ≤31 for monthly with custom resetDay).
    func calculateSpent(for category: CustomCategory, store: TransactionStore) -> Double {
        let cal = Calendar.current
        let now = Date()

        switch category.budgetPeriod {
        case .yearly:
            let y = Int16(cal.component(.year, from: now))
            return readBucket(category: category.name, y: y, m: 0, d: 0, store: store)

        case .monthly where category.budgetResetDay == 1:
            let y = Int16(cal.component(.year, from: now))
            let m = Int16(cal.component(.month, from: now))
            return readBucket(category: category.name, y: y, m: m, d: 0, store: store)

        case .monthly:
            return sumDailyBuckets(in: monthlyPeriod(resetDay: category.budgetResetDay, now: now),
                                   category: category.name,
                                   store: store)

        case .weekly:
            return sumDailyBuckets(in: Self.weeklyPeriod(now: now),
                                   category: category.name,
                                   store: store)
        }
    }

    /// Budget period start date. Kept for back-compat with callers that need
    /// to display the period boundaries (e.g. BudgetSettingsSection preview).
    func budgetPeriodStart(for category: CustomCategory) -> Date {
        Self.periodStart(of: category, now: Date())
    }

    nonisolated static func periodStart(of category: CustomCategory, now: Date) -> Date {
        switch category.budgetPeriod {
        case .weekly:  return weeklyPeriod(now: now).start
        case .monthly: return monthlyBounds(resetDay: category.budgetResetDay, now: now).start
        case .yearly:  return Calendar.current.dateInterval(of: .year, for: now)?.start ?? now
        }
    }

    /// The day the next budget period starts.
    func budgetPeriodEnd(for category: CustomCategory, now: Date = Date()) -> Date? {
        let cal = Calendar.current
        switch category.budgetPeriod {
        case .weekly:  return cal.date(byAdding: .day, value: 7, to: Self.weeklyPeriod(now: now).start)
        case .monthly: return Self.monthlyBounds(resetDay: category.budgetResetDay, now: now).end
        case .yearly:  return cal.dateInterval(of: .year, for: now)?.end
        }
    }

    // MARK: - Pace

    /// How the current budget period goes, for DesignKit's `SpendPaceChart` on the category's
    /// screen: the running total at the end of each day from the period's start through today,
    /// and the period's length. The last total equals `calculateSpent`. A bucket read per day
    /// so far: ≤31, or ≤366 for a yearly budget (dictionary reads, no transactions).
    /// `nil` without a budget and for an income category.
    func budgetPace(for category: CustomCategory, now: Date = Date()) -> BudgetPace? {
        guard let limit = category.budgetAmount, limit > 0,
              category.type == .expense, let store else { return nil }
        let cal = Calendar.current
        let start: Date
        let end: Date?
        switch category.budgetPeriod {
        case .weekly:
            start = Self.weeklyPeriod(now: now).start
            end = cal.date(byAdding: .day, value: 7, to: start)
        case .monthly:
            let month = Self.monthlyBounds(resetDay: category.budgetResetDay, now: now)
            start = month.start
            end = month.end
        case .yearly:
            start = cal.dateInterval(of: .year, for: now)?.start ?? now
            end = cal.date(byAdding: .year, value: 1, to: start)
        }
        var spentByDay: [Double] = []
        var running = 0.0
        var cursor = cal.startOfDay(for: start)
        while cursor <= now {
            let comps = cal.dateComponents([.year, .month, .day], from: cursor)
            running += readBucket(
                category: category.name,
                y: Int16(comps.year ?? 0), m: Int16(comps.month ?? 0), d: Int16(comps.day ?? 0),
                store: store
            )
            spentByDay.append(running)
            guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        let length = end.flatMap { cal.dateComponents([.day], from: cal.startOfDay(for: start), to: $0).day } ?? 0
        return BudgetPace(start: start, days: max(length, spentByDay.count), spentByDay: spentByDay, limit: limit)
    }

    // MARK: - Private — period boundaries

    nonisolated static func weeklyPeriod(now: Date, calendar cal: Calendar = AppCalendar.current) -> DateInterval {
        let start = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        return DateInterval(start: start, end: now)
    }

    private func monthlyPeriod(resetDay: Int, now: Date) -> DateInterval {
        DateInterval(start: Self.monthlyBounds(resetDay: resetDay, now: now).start, end: now)
    }

    /// The monthly period `now` falls in: its first day, never after `now`, and the first day of
    /// the next one. A month without the reset day resets on its last day (31 → 28 February).
    /// `Calendar.date(from:)` turns 31 February into 3 March instead, which on 1 and 2 February
    /// put the start after `now`, and `DateInterval` traps on that.
    nonisolated static func monthlyBounds(
        resetDay: Int, now: Date, calendar cal: Calendar = .current
    ) -> (start: Date, end: Date) {
        let thisMonth = cal.dateInterval(of: .month, for: now)?.start ?? cal.startOfDay(for: now)
        func reset(monthsAway: Int) -> Date {
            let month = cal.date(byAdding: .month, value: monthsAway, to: thisMonth) ?? thisMonth
            let days = cal.range(of: .day, in: .month, for: month)?.count ?? 28
            return cal.date(byAdding: .day, value: min(max(resetDay, 1), days) - 1, to: month) ?? month
        }
        let current = reset(monthsAway: 0)
        return current > now ? (reset(monthsAway: -1), current) : (current, reset(monthsAway: 1))
    }

    // MARK: - Private — bucket reads

    private func readBucket(category: String, y: Int16, m: Int16, d: Int16, store: TransactionStore) -> Double {
        let key = CategoryAggregate.makeId(category: category, year: y, month: m, day: d)
        // Budget "spent" is EXPENSE-only (C-6): a non-expense tx tagged to a
        // budgeted expense category must not inflate it. Read `expenseAmount`,
        // not `totalAmount` (which sums all aggregatable types).
        return store.categoryAggregatesByKey[key]?.expenseAmount ?? 0
    }

    /// Sum daily buckets between the two dates, inclusive of start, exclusive of end+1day.
    /// Bounded at ≤31 lookups (monthly) or ≤7 (weekly), so this is effectively O(1).
    private func sumDailyBuckets(in range: DateInterval, category: String, store: TransactionStore) -> Double {
        let cal = Calendar.current
        var total = 0.0
        var cursor = cal.startOfDay(for: range.start)
        let limit = range.end
        while cursor <= limit {
            let comps = cal.dateComponents([.year, .month, .day], from: cursor)
            total += readBucket(
                category: category,
                y: Int16(comps.year ?? 0),
                m: Int16(comps.month ?? 0),
                d: Int16(comps.day ?? 0),
                store: store
            )
            guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return total
    }
}

// MARK: - Static Helpers

extension CategoryBudgetService {
    /// Create budget service with all dependencies.
    static func create(store: TransactionStore) -> CategoryBudgetService {
        CategoryBudgetService(store: store)
    }

    // MARK: - Legacy array-based API (Insights only)
    //
    // InsightsService runs `nonisolated` on a background actor and cannot read
    // MainActor-isolated TransactionStore indexes. It works on a snapshot
    // `[Transaction]` array passed in from the orchestrator, so we keep an
    // array-scanning path here exclusively for that consumer.
    //
    // DO NOT call from Views / ViewModels — they should use the store-backed
    // instance methods which are O(≤31), not O(N_tx).

    /// O(N_tx) scan of a transactions snapshot.
    /// `rates`: one frozen table for a walk over several categories (Insights takes one
    /// per refresh); nil converts through the live cache, as before.
    nonisolated static func budgetProgress(
        for category: CustomCategory,
        transactions: [Transaction],
        baseCurrency: String?,
        rates: RateSnapshot? = nil
    ) -> BudgetProgress? {
        guard let budgetAmount = category.budgetAmount,
              budgetAmount > 0,
              category.type == .expense else { return nil }
        let spent = calculateSpentLegacy(
            for: category,
            transactions: transactions,
            baseCurrency: baseCurrency,
            rates: rates
        )
        return BudgetProgress(budgetAmount: budgetAmount, spent: spent)
    }

    /// O(N_tx) scan of a transactions snapshot, converting amounts to base currency
    /// via `CategoryBudgetCurrency.toBase`.
    ///
    /// Dates go through `FastDateParser`, which returns the same `Date` as
    /// `DateFormatters.dateFormatter` for every input (pinned by `FastDateParserTests`);
    /// the formatter cost ~13 µs per expense of the category. The sum runs in array order
    /// from 0, like the `filter` + `reduce` it replaced, so totals are bit-identical
    /// (`InsightsBudgetOnceTests`).
    nonisolated static func calculateSpentLegacy(
        for category: CustomCategory,
        transactions: [Transaction],
        baseCurrency: String?,
        rates: RateSnapshot? = nil
    ) -> Double {
        spent(
            for: category,
            transactions: transactions,
            baseCurrency: baseCurrency,
            from: legacyBudgetPeriodStart(for: category),
            through: Date(),
            rates: rates
        )
    }

    /// What `category` spent from `periodStart` through `periodEnd` (both inclusive), in base currency: the
    /// same filter and conversion as the current period's, for a period that is over (Ten's
    /// "month inside the budgets", TenMomentRules.budgetMonthKept).
    nonisolated static func spent(
        for category: CustomCategory,
        transactions: [Transaction],
        baseCurrency: String?,
        from periodStart: Date,
        through periodEnd: Date,
        rates: RateSnapshot? = nil
    ) -> Double {
        var spent = 0.0
        for tx in transactions where tx.category == category.name && tx.type == .expense {
            guard let d = FastDateParser.date(from: tx.date),
                  d >= periodStart && d <= periodEnd else { continue }
            guard let base = baseCurrency else {
                spent += tx.amount
                continue
            }
            if let rates {
                spent += CategoryBudgetCurrency.toBase(amount: tx.amount, from: tx.currency, base: base, rates: rates).amount
            } else {
                spent += CategoryBudgetCurrency.toBase(amount: tx.amount, from: tx.currency, base: base).amount
            }
        }
        return spent
    }

    nonisolated static func legacyBudgetPeriodStart(for category: CustomCategory, now: Date = Date()) -> Date {
        // NB: do NOT short-circuit to `now` when budgetStartDate is nil (legacy data can
        // have a budget without a stored start date). The period is derived from the
        // reset day / calendar like the store path, so the two agree.
        let cal = Calendar.current
        switch category.budgetPeriod {
        case .weekly:
            return AppCalendar.current.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        case .monthly:
            return monthlyBounds(resetDay: category.budgetResetDay, now: now, calendar: cal).start
        case .yearly:
            return cal.dateInterval(of: .year, for: now)?.start ?? now
        }
    }

    // MARK: - Projection (Insights only)

    /// Days a budget's period has, and how many have passed with today. The period is the budget's
    /// own: a month from its reset day, not the calendar's.
    nonisolated static func periodDays(
        for category: CustomCategory, now: Date = Date()
    ) -> (elapsed: Int, total: Int) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: legacyBudgetPeriodStart(for: category, now: now))
        let end: Date?
        switch category.budgetPeriod {
        case .weekly:  end = cal.date(byAdding: .day, value: 7, to: start)
        case .monthly: end = monthlyBounds(resetDay: category.budgetResetDay, now: now, calendar: cal).end
        case .yearly:  end = cal.date(byAdding: .year, value: 1, to: start)
        }
        let elapsed = (cal.dateComponents([.day], from: start, to: cal.startOfDay(for: now)).day ?? 0) + 1
        let total = end.flatMap { cal.dateComponents([.day], from: start, to: $0).day } ?? elapsed
        return (elapsed, max(total, elapsed))
    }

    /// Different days with everyday spending a projection needs: fewer say nothing of a pace.
    nonisolated static let projectionMinSpendingDays = 4

    /// What the category will have spent by the end of its budget's period: `spent` so far, the
    /// payments already planned in the rest of it, and its everyday pace for the days left.
    ///
    /// Everyday leaves out what does not come again in the period: a series' own rows (the next
    /// one is planned), a purchase marked as one-off, and a payment larger than all the others
    /// together, such as rent recorded by hand. The pace counts only after a quarter of the period (at least 7 days), and with
    /// spending on `projectionMinSpendingDays` days: rent paid on the 1st used to be spread over
    /// the month and "projected" four times the budget.
    nonisolated static func projectedSpent(
        for category: CustomCategory,
        spent: Double,
        transactions: [Transaction],
        baseCurrency: String,
        rates: RateSnapshot,
        now: Date = Date()
    ) -> Double {
        let cal = Calendar.current
        let days = periodDays(for: category, now: now)
        let start = cal.startOfDay(for: legacyBudgetPeriodStart(for: category, now: now))
        guard days.elapsed < days.total,
              let end = cal.date(byAdding: .day, value: days.total, to: start) else { return spent }

        var planned = 0.0
        var amounts: [Double] = []
        var spendingDays = Set<String>()
        for tx in transactions where tx.category == category.name && tx.type == .expense {
            guard let day = FastDateParser.date(from: tx.date), day >= start, day < end else { continue }
            let amount = CategoryBudgetCurrency.toBase(
                amount: tx.amount, from: tx.currency, base: baseCurrency, rates: rates
            ).amount
            if day > now {
                planned += amount
            } else if tx.recurringSeriesId == nil, !tx.isOneOff {
                amounts.append(amount)
                spendingDays.insert(tx.date)
            }
        }

        guard days.elapsed >= max(7, days.total / 4),
              spendingDays.count >= projectionMinSpendingDays else { return spent + planned }
        amounts.sort()
        var everyday = amounts.reduce(0, +)
        while let largest = amounts.last, largest > everyday - largest {
            everyday -= largest
            amounts.removeLast()
        }
        return spent + planned + everyday / Double(days.elapsed) * Double(days.total - days.elapsed)
    }
}
