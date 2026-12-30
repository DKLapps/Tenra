//
//  TransactionStore+Recurring.swift
//  Tenra
//
//  Created on 2026-02-09
//
//  Recurring transaction operations for TransactionStore.
//

import Foundation
import os

// MARK: - Recurring CRUD Operations

extension TransactionStore {
    private static let recurringLogger = Logger(subsystem: "Tenra", category: "TransactionStore.Recurring")

    /// Computed properties for recurring data

    /// Get all subscriptions (convenience)
    /// The subscriptions, in the person's order (DesignKit 8.0.0's drag to reorder); those
    /// never moved after, as they were added.
    var subscriptions: [RecurringSeries] {
        let all = recurringSeries.filter { $0.isSubscription }
        guard all.contains(where: { $0.order != nil }) else { return all }
        return all.enumerated().sorted { lhs, rhs in
            switch (lhs.element.order, rhs.element.order) {
            case let (l?, r?) where l != r: return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// Puts the subscriptions in the order the person dragged them to.
    func reorderSubscriptions(_ orderedIds: [String]) {
        recurringStore.reorderSeries(orderedIds)
    }

    /// Get active subscriptions (convenience)
    var activeSubscriptions: [RecurringSeries] {
        subscriptions.filter { $0.subscriptionStatus == .active && $0.isActive }
    }

    // MARK: - Create Recurring Series

    /// Create a new recurring series.
    /// Generates all missing past occurrences (if startDate is historical) + exactly 1 future
    /// occurrence. This replaces the old 3-month horizon which failed for yearly frequency.
    /// - Parameters:
    ///   - series: The recurring series to create
    ///   - type: income or expense when the caller knows it (the add form does); nil reads it
    ///     from the category (`occurrenceType(of:)`)
    /// - Throws: TransactionStoreError if validation fails
    func createSeries(_ series: RecurringSeries, type: TransactionType? = nil) async throws {
        try await createSeries(series, type: type, firstOccurrenceId: nil)
    }

    /// Create a new recurring series whose FIRST occurrence is a transaction that already
    /// exists (a one-off made recurring on the edit screen).
    ///
    /// The transaction is linked to the series and recorded as its occurrence on
    /// `series.startDate`, so the generator resumes from the next period; later occurrences
    /// generate exactly as in `createSeries(_:)`. Calling plain `createSeries(_:)` and linking
    /// the transaction afterwards left two transactions on that date: the user's one and the
    /// generated occurrence 0. The transaction keeps its id, so its subcategory links stay.
    ///
    /// `series.startDate` is the date the transaction is saved with (the edit screen builds
    /// both from the same date). Nothing changes when this throws.
    /// - Throws: `transactionNotFound` if the transaction is not in the store, or the
    ///   `createSeries(_:)` validation errors.
    func createSeries(_ series: RecurringSeries, firstOccurrence transaction: Transaction) async throws {
        try await createSeries(series, type: transaction.type == .income ? .income : .expense, firstOccurrenceId: transaction.id)
    }

    private func createSeries(_ series: RecurringSeries, type: TransactionType?, firstOccurrenceId: String?) async throws {
        // 1. Validate series (and that its first occurrence exists) before changing anything
        try validateSeries(series)
        if let firstOccurrenceId, transactionById[firstOccurrenceId] == nil {
            throw TransactionStoreError.transactionNotFound
        }

        // 2. Create event (this adds series to recurringSeries array)
        let event = TransactionEvent.seriesCreated(series)
        try await apply(event)

        // 3. An existing first occurrence: link it and record its occurrence, so the
        //    generator below does not add a copy of it for the start date.
        var hasFutureOccurrence = false
        if let firstOccurrenceId, let first = transactionById[firstOccurrenceId] {
            let occurrence = RecurringOccurrence(
                seriesId: series.id,
                occurrenceDate: series.startDate,
                transactionId: first.id
            )
            let linked = Transaction(
                id: first.id,
                date: first.date,
                description: first.description,
                amount: first.amount,
                currency: first.currency,
                convertedAmount: first.convertedAmount,
                type: first.type,
                category: first.category,
                subcategory: first.subcategory,
                accountId: first.accountId,
                targetAccountId: first.targetAccountId,
                accountName: first.accountName,
                targetAccountName: first.targetAccountName,
                targetCurrency: first.targetCurrency,
                targetAmount: first.targetAmount,
                recurringSeriesId: series.id,
                recurringOccurrenceId: occurrence.id,
                createdAt: first.createdAt,
                isOneOff: first.isOneOff
            )
            try await apply(TransactionEvent.updated(old: first, new: linked))
            recurringStore.appendOccurrences([occurrence])
            recurringStore.saveOccurrences()

            // A future-dated first occurrence already is the series' one future
            // occurrence (the invariant extendAllActiveSeriesHorizons keeps).
            let today = Calendar.current.startOfDay(for: Date())
            if let startDate = FastDateParser.date(from: series.startDate), startDate > today {
                hasFutureOccurrence = true
            }
        }

        // 4. Generate initial transactions: past backfill + 1 future occurrence
        //    (no horizon cap — works correctly for all frequencies including .yearly)
        if !hasFutureOccurrence {
            let existingTransactionIds = transactionIdSet
            let result = recurringGenerator.generateUpToNextFuture(
                series: series,
                type: type ?? occurrenceType(of: series),
                existingOccurrences: recurringOccurrences,
                existingTransactionIds: existingTransactionIds,
                transactionDays: transactionDays(ofSeries: series.id),
                accounts: accounts,
                baseCurrency: baseCurrency
            )

            if !result.transactions.isEmpty {
                try await apply(TransactionEvent.bulkAdded(result.transactions))
                recurringStore.appendOccurrences(result.occurrences)
                recurringStore.saveOccurrences()
            }
        }

        // 5. Schedule notifications if subscription
        if series.isSubscription, series.subscriptionStatus == .active {
            if let nextChargeDate = calculateNextChargeDate(for: series) {
                await SubscriptionNotificationScheduler.shared.scheduleNotifications(
                    for: series,
                    nextChargeDate: nextChargeDate
                )
            }
        }
    }

    // MARK: - Update Recurring Series

    /// Update an existing recurring series.
    /// If frequency or startDate changed, deletes the existing future occurrence and
    /// regenerates a new one to reflect the updated schedule.
    /// - Parameter series: The updated recurring series
    /// - Throws: TransactionStoreError if series not found or validation fails
    func updateSeries(_ series: RecurringSeries) async throws {
        // 1. Find existing series
        guard let old = seriesById[series.id] else {
            throw TransactionStoreError.seriesNotFound
        }

        // 2. Validate
        try validateSeries(series)

        // 3. If frequency or startDate changed → delete future occurrence so it gets regenerated
        let scheduleChanged = old.frequency != series.frequency || old.startDate != series.startDate
        var series = series
        // A new start date on or after the day of a resume is where the person wants it to begin:
        // a subscription taken up again today is charged today.
        if old.startDate != series.startDate, let settled = old.lastGeneratedDate, old.startDate < settled, series.startDate >= settled {
            series.lastGeneratedDate = nil
        }
        if scheduleChanged {
            let today = Calendar.current.startOfDay(for: Date())
            let futureTxs = transactions.filter { tx in
                guard tx.recurringSeriesId == series.id else { return false }
                guard let date = DateFormatters.dateFormatter.date(from: tx.date) else { return false }
                return date > today
            }
            // One bulk event (TransactionStore+BulkMutations), not an apply per row.
            try await deleteTransactionsInBulk(futureTxs)
            recurringStore.removeOccurrences(seriesId: series.id, afterDate: today)
        }

        // 4. Update series metadata
        let event = TransactionEvent.seriesUpdated(old: old, new: series)
        try await apply(event)

        // 5. If schedule changed (or no future tx exists) — generate the new next occurrence
        if scheduleChanged {
            let existingTransactionIds = transactionIdSet
            let result = recurringGenerator.generateUpToNextFuture(
                series: series,
                type: occurrenceType(of: series),
                existingOccurrences: recurringOccurrences,
                existingTransactionIds: existingTransactionIds,
                transactionDays: transactionDays(ofSeries: series.id),
                accounts: accounts,
                baseCurrency: baseCurrency
            )
            if !result.transactions.isEmpty {
                try await apply(TransactionEvent.bulkAdded(result.transactions))
                recurringStore.appendOccurrences(result.occurrences)
                recurringStore.saveOccurrences()
            }
        }

        // 6. Update notifications if subscription
        if series.isSubscription {
            SubscriptionNotificationScheduler.shared.cancelNotifications(for: series.id)
            if series.subscriptionStatus == .active {
                if let nextChargeDate = calculateNextChargeDate(for: series) {
                    await SubscriptionNotificationScheduler.shared.scheduleNotifications(
                        for: series,
                        nextChargeDate: nextChargeDate
                    )
                }
            }
        }
    }

    // MARK: - Stop Recurring Series

    /// Stop a recurring series (no more future transactions).
    /// Deletes all recurring transactions strictly after `fromDate`, then marks the series
    /// as inactive. Transactions on `fromDate` itself are kept (already executed).
    /// - Parameters:
    ///   - seriesId: The ID of the series to stop
    ///   - fromDate: Cutoff date string (inclusive); transactions AFTER this date are deleted
    /// - Throws: TransactionStoreError if series not found
    func stopSeries(id seriesId: String, fromDate: String) async throws {
        // 1. Validate series exists
        guard recurringSeries.contains(where: { $0.id == seriesId }) else {
            throw TransactionStoreError.seriesNotFound
        }

        // 2. Delete future recurring transactions (strictly after fromDate), in one bulk
        //    event: removed from self.transactions and CoreData together.
        let cutoff = DateFormatters.dateFormatter.date(from: fromDate) ?? Date()
        let futureTxs = transactions.filter { tx in
            guard tx.recurringSeriesId == seriesId else { return false }
            guard let txDate = DateFormatters.dateFormatter.date(from: tx.date) else { return false }
            return txDate > cutoff
        }
        try await deleteTransactionsInBulk(futureTxs)

        // 3. Prune future occurrences from in-memory store.
        //    persistIncremental(.seriesStopped) calls saveOccurrences() which persists the result.
        recurringStore.removeOccurrences(seriesId: seriesId, afterDate: cutoff)

        // 4. Mark series as stopped (isActive = false) + persist via saveSeries()
        let event = TransactionEvent.seriesStopped(seriesId: seriesId, fromDate: fromDate)
        try await apply(event)

        // 5. Cancel notifications
        SubscriptionNotificationScheduler.shared.cancelNotifications(for: seriesId)
    }

    // MARK: - Delete Recurring Series

    /// Delete a recurring series
    /// - Parameters:
    ///   - seriesId: The ID of the series to delete
    ///   - deleteTransactions: If true, deletes all transactions; if false, converts to regular transactions
    /// - Throws: TransactionStoreError if series not found
    func deleteSeries(id seriesId: String, deleteTransactions: Bool = true) async throws {
        // 1. Validate series exists
        guard recurringSeries.contains(where: { $0.id == seriesId }) else {
            throw TransactionStoreError.seriesNotFound
        }

        // 2. Handle transactions belonging to this series BEFORE deleting the series
        let seriesTransactions = transactions.filter { $0.recurringSeriesId == seriesId }
        if deleteTransactions {
            // Delete all transactions for this series (same pattern as stopSeries)
            try await deleteTransactionsInBulk(seriesTransactions)
        } else {
            // Convert recurring transactions to regular (detach from series), one bulk event
            var detached: [TransactionChange] = []
            detached.reserveCapacity(seriesTransactions.count)
            for tx in seriesTransactions {
                let converted = Transaction(
                    id: tx.id,
                    date: tx.date,
                    description: tx.description,
                    amount: tx.amount,
                    currency: tx.currency,
                    convertedAmount: tx.convertedAmount,
                    type: tx.type,
                    category: tx.category,
                    subcategory: tx.subcategory,
                    accountId: tx.accountId,
                    targetAccountId: tx.targetAccountId,
                    accountName: tx.accountName,
                    targetAccountName: tx.targetAccountName,
                    targetCurrency: tx.targetCurrency,
                    targetAmount: tx.targetAmount,
                    recurringSeriesId: nil,
                    recurringOccurrenceId: nil,
                    createdAt: tx.createdAt,
                    isOneOff: tx.isOneOff
                )
                detached.append(TransactionChange(old: tx, new: converted))
            }
            if !detached.isEmpty {
                try await apply(TransactionEvent.bulkUpdated(detached))
            }
        }

        // 3. Clean up occurrences for this series
        recurringStore.removeAllOccurrences(for: seriesId)

        // 4. Create event and apply (removes series from RecurringStore + persists)
        let event = TransactionEvent.seriesDeleted(seriesId: seriesId, deleteTransactions: deleteTransactions)
        try await apply(event)

        // 5. Cancel notifications
        SubscriptionNotificationScheduler.shared.cancelNotifications(for: seriesId)
    }

    // MARK: - Private Validation

    /// Validate recurring series data
    private func validateSeries(_ series: RecurringSeries) throws {
        // Amount must be positive
        guard series.amount > 0 else {
            throw TransactionStoreError.invalidAmount
        }

        // Start date must be valid format
        let dateFormatter = DateFormatters.dateFormatter
        guard dateFormatter.date(from: series.startDate) != nil else {
            throw TransactionStoreError.invalidStartDate
        }

        // Account must exist (if specified)
        if let accountId = series.accountId, !accountId.isEmpty {
            guard accounts.contains(where: { $0.id == accountId }) else {
                throw TransactionStoreError.accountNotFound
            }
        }

        // Category must exist
        if !series.category.isEmpty {
            guard categories.contains(where: { $0.name == series.category }) else {
                throw TransactionStoreError.categoryNotFound
            }
        }
    }

    /// Calculate next charge date for a subscription
    private func calculateNextChargeDate(for series: RecurringSeries) -> Date? {
        return SubscriptionNotificationScheduler.shared.calculateNextChargeDate(for: series)
    }

    // MARK: - Query Operations (with LRU Cache)

    /// Get next charge date for a subscription
    /// Uses cached computation for performance
    /// - Parameter seriesId: The subscription ID
    /// - Returns: Next charge date or nil if not found
    func nextChargeDate(for seriesId: String) -> Date? {
        guard let series = seriesById[seriesId] else {
            return nil
        }

        // Calculate next charge date
        return calculateNextChargeDate(for: series)
    }

    /// Generate all recurring transactions for the current horizon
    /// Used for initial data loading or manual refresh
    /// - Parameter horizon: Number of months to generate (default: 3)
    /// - Returns: Array of all generated transactions
    func generateAllRecurringTransactions(horizon: Int = 3) -> [Transaction] {
        let activeSeries = recurringSeries.filter { $0.isActive }
        let existingTransactionIds = transactionIdSet

        let result = recurringGenerator.generateTransactions(
            series: activeSeries,
            existingOccurrences: recurringOccurrences,
            existingTransactionIds: existingTransactionIds,
            accounts: accounts,
            baseCurrency: baseCurrency,
            horizonMonths: horizon,
            typeOf: { occurrenceType(of: $0) }
        )


        return result.transactions
    }

    // MARK: - Horizon Extension (Single Next Occurrence Model)

    /// Ensures every active series has exactly 1 future transaction.
    /// Called on app foreground and after full data load.
    ///
    /// For each active series:
    ///   - If a future transaction already exists → skip (invariant satisfied)
    ///   - Otherwise → generateUpToNextFuture: fills in missing past occurrences + creates 1 future
    func extendAllActiveSeriesHorizons() async {
        // Reentrancy guard: loadData() and applicationDidBecomeActive can both trigger this
        // concurrently on startup. Without the guard, two interleaving calls generate duplicate
        // transactions (each takes a snapshot before the other's apply() completes).
        guard !isExtendingHorizons else {
            Self.recurringLogger.debug("extendAllActiveSeriesHorizons: skipped — already running")
            return
        }
        isExtendingHorizons = true
        defer { isExtendingHorizons = false }

        let activeSeries = recurringSeries.filter { $0.isActive }
        guard !activeSeries.isEmpty else { return }

        let today = Calendar.current.startOfDay(for: Date())

        // Pre-compute the set of seriesIds that already have a future transaction.
        // Single O(N) scan over all transactions, then O(1) lookup per series — replaces
        // the previous O(N × M) pattern that scanned 19k transactions for every active
        // series and contributed to a multi-second MainActor block at startup.
        var seriesIdsWithFutureTx: Set<String> = []
        seriesIdsWithFutureTx.reserveCapacity(activeSeries.count)
        for tx in transactions {
            guard let seriesId = tx.recurringSeriesId else { continue }
            if seriesIdsWithFutureTx.contains(seriesId) { continue }
            guard let date = FastDateParser.date(from: tx.date) else { continue }
            if date > today {
                seriesIdsWithFutureTx.insert(seriesId)
            }
        }

        let dueSeries = activeSeries.filter { !seriesIdsWithFutureTx.contains($0.id) }
        guard !dueSeries.isEmpty else { return }

        // An occurrence in another currency than its account's posts converted
        // (TransactionConversion). At launch the rate cache can still be cold (prewarm runs
        // in parallel), and an occurrence generated then stored no conversion: the balance
        // moved by the raw foreign amount. Load the missing rates first; a series still
        // without one waits for the next pass instead of posting a wrong amount.
        let missingRate = seriesMissingRate(dueSeries)
        if !missingRate.currencies.isEmpty {
            await TransactionConversion.loadRates(missingRate.currencies)
        }
        let stillMissing = seriesMissingRate(dueSeries).seriesIds
        if !stillMissing.isEmpty {
            Self.recurringLogger.info("extendAllActiveSeriesHorizons: \(stillMissing.count) series wait for an exchange rate")
        }

        // Collect every series' backfill first, then persist ONCE. The previous
        // per-series apply() ran a CoreData save + FRC section rebuild over 19k rows
        // for EVERY series with a backlog — after N days away that was S main-thread
        // hitches in a row at startup. Series are independent (deterministic per-series
        // tx ids), so generating against one pre-loop snapshot is equivalent. Taken after
        // the rate load above: a series created meanwhile already has its transactions.
        let existingTransactionIds = transactionIdSet
        var pendingTransactions: [Transaction] = []
        var pendingOccurrences: [RecurringOccurrence] = []

        for series in dueSeries {
            guard !stillMissing.contains(series.id) else { continue }
            // The series' transactions are checked again here, after the await above.
            guard !hasFutureTransaction(series.id, today: today) else { continue }

            // Generate backfill (past gaps) + 1 future
            let result = recurringGenerator.generateUpToNextFuture(
                series: series,
                type: occurrenceType(of: series),
                existingOccurrences: recurringOccurrences,
                existingTransactionIds: existingTransactionIds,
                transactionDays: transactionDays(ofSeries: series.id),
                accounts: accounts,
                baseCurrency: baseCurrency
            )

            guard !result.transactions.isEmpty else { continue }
            pendingTransactions.append(contentsOf: result.transactions)
            pendingOccurrences.append(contentsOf: result.occurrences)

            // Yield between series so the MainActor can interleave higher-priority UI
            // work (input handling, layout) while a many-series backlog generates.
            await Task.yield()
        }

        guard !pendingTransactions.isEmpty else { return }

        do {
            try await apply(TransactionEvent.bulkAdded(pendingTransactions))
        } catch {
            Self.recurringLogger.error("extendAllActiveSeriesHorizons: failed to apply bulk event for \(pendingTransactions.count) generated tx: \(error.localizedDescription)")
        }

        // Track occurrences
        recurringStore.appendOccurrences(pendingOccurrences)
        recurringStore.saveOccurrences()
    }

    /// The days ("yyyy-MM-dd") of the transactions linked to `seriesId`, from the series
    /// index. The generator counts them as existing occurrences
    /// (`RecurringTransactionGenerator.generateUpToNextFuture`).
    func transactionDays(ofSeries seriesId: String) -> Set<String> {
        guard let linked = transactionsBySeriesId[seriesId] else { return [] }
        return Set(linked.map(\.date))
    }

    /// What the transactions of `series` are: income in an income category, an expense in an
    /// expense one. A series keeps no type, so a name both kinds share, or one whose category
    /// was deleted, is settled by the transactions it already has (`createSeries` gets the
    /// first one's type from its caller).
    func occurrenceType(of series: RecurringSeries) -> TransactionType {
        let types = Set(categories.filter { $0.name == series.category }.map(\.type))
        if types.count == 1 { return types.contains(.income) ? .income : .expense }
        return transactionsBySeriesId[series.id]?.contains { $0.type == .income } == true ? .income : .expense
    }

    /// Whether `seriesId` already has a transaction dated after `today`.
    private func hasFutureTransaction(_ seriesId: String, today: Date) -> Bool {
        guard let linked = transactionsBySeriesId[seriesId] else { return false }
        return linked.contains { tx in
            guard let date = FastDateParser.date(from: tx.date) else { return false }
            return date > today
        }
    }

    /// The series among `series` whose occurrences need a rate the cache doesn't have (an
    /// amount in another currency than the account's), and the currencies to load for them.
    private func seriesMissingRate(_ series: [RecurringSeries]) -> (seriesIds: Set<String>, currencies: Set<String>) {
        var seriesIds = Set<String>()
        var currencies = Set<String>()
        for item in series {
            guard let accountCurrency = item.accountId.flatMap({ accountById[$0]?.currency }),
                  accountCurrency != item.currency,
                  TransactionConversion.cachedRate(1, item.currency, accountCurrency) == nil
            else { continue }
            seriesIds.insert(item.id)
            currencies.insert(item.currency)
            currencies.insert(accountCurrency)
        }
        return (seriesIds, currencies)
    }

    /// Pause a subscription (subscription-specific convenience method)
    /// - Parameter seriesId: The subscription ID to pause
    /// - Throws: TransactionStoreError if series not found or not a subscription
    func pauseSubscription(id seriesId: String) async throws {
        // 1. Find series
        guard let series = seriesById[seriesId] else {
            throw TransactionStoreError.seriesNotFound
        }

        guard series.isSubscription else {
            throw TransactionStoreError.invalidSeriesData
        }

        // 2. Update with paused status — both isActive and status must be updated in tandem
        var updated = series
        updated.status = .paused
        updated.isActive = false
        // The day of the pause, for `resumeSeries`.
        if series.isActive {
            recurringStore.noteStopped(series)
            updated.lastGeneratedDate = DateFormatters.dateFormatter.string(from: Date())
        }

        try await updateSeries(updated)

        // Delete future transactions since series is now paused
        let today = Calendar.current.startOfDay(for: Date())
        let futureTxs = transactions.filter { tx in
            guard tx.recurringSeriesId == seriesId else { return false }
            guard let txDate = DateFormatters.dateFormatter.date(from: tx.date) else { return false }
            return txDate > today
        }
        try await deleteTransactionsInBulk(futureTxs)

        // Prune future occurrences too (M-5). updateSeries only prunes occurrences
        // when the schedule changes; a pause leaves them orphaned, so resume could
        // skip a period or gap. Mirror stopSeries: drop occurrences after today and
        // persist the pruned list.
        recurringStore.removeOccurrences(seriesId: seriesId, afterDate: today)
        recurringStore.saveOccurrences()
    }

    /// Resume a subscription (subscription-specific convenience method)
    /// Delegates to resumeSeries after validating it is a subscription.
    /// - Parameter seriesId: The subscription ID to resume
    /// - Throws: TransactionStoreError if series not found or not a subscription
    func resumeSubscription(id seriesId: String) async throws {
        guard let series = seriesById[seriesId] else {
            throw TransactionStoreError.seriesNotFound
        }
        guard series.isSubscription else {
            throw TransactionStoreError.invalidSeriesData
        }
        try await resumeSeries(id: seriesId)
    }

    /// Resume any recurring series (subscriptions and generic recurring).
    /// Sets isActive = true (and status = .active for subscriptions), then generates
    /// the next future occurrence so the series is immediately visible again.
    ///
    /// Nothing is recorded for the time it stood still: the first new occurrence is after
    /// today. Resuming on the day it was stopped is an undo ("Stop recurring" on an older
    /// transaction deletes the ones after it): what that day's stop deleted comes back.
    /// - Parameter seriesId: The series ID to resume
    /// - Throws: TransactionStoreError if series not found
    func resumeSeries(id seriesId: String) async throws {
        // 1. Find existing series
        guard let series = seriesById[seriesId] else {
            throw TransactionStoreError.seriesNotFound
        }

        // 2. Build updated series with isActive = true
        var updated = series
        updated.isActive = true
        if updated.kind == .subscription {
            updated.status = .active
        }
        let today = DateFormatters.dateFormatter.string(from: Date())
        if !series.isActive {
            // The day of the stop: an undo, back to what the series had before it.
            updated.lastGeneratedDate = series.lastGeneratedDate == today
                ? recurringStore.dateBeforeStop(seriesId, unknown: today)
                : today
        }

        // 3. Persist the reactivation via updateSeries
        //    (scheduleChanged will be false → existing past txs are preserved)
        try await updateSeries(updated)

        // 4. Generate the next future occurrence
        //    updateSeries skips generation when only isActive/status changed,
        //    so we trigger it manually here.
        let existingTransactionIds = transactionIdSet
        let result = recurringGenerator.generateUpToNextFuture(
            series: updated,
            type: occurrenceType(of: updated),
            existingOccurrences: recurringOccurrences,
            existingTransactionIds: existingTransactionIds,
            transactionDays: transactionDays(ofSeries: updated.id),
            accounts: accounts,
            baseCurrency: baseCurrency
        )
        if !result.transactions.isEmpty {
            try await apply(TransactionEvent.bulkAdded(result.transactions))
            recurringStore.appendOccurrences(result.occurrences)
            recurringStore.saveOccurrences()
        }

        // 5. Reschedule notifications if subscription
        if updated.isSubscription {
            if let nextChargeDate = calculateNextChargeDate(for: updated) {
                await SubscriptionNotificationScheduler.shared.scheduleNotifications(
                    for: updated,
                    nextChargeDate: nextChargeDate
                )
            }
        }
    }

    /// Calculate total monthly cost of all active subscriptions in a target currency
    /// - Parameter targetCurrency: The currency to convert all amounts to
    /// - Returns: Tuple with total amount and list of individual conversions
    func calculateSubscriptionsTotalInCurrency(_ targetCurrency: String) async -> (total: Decimal, conversions: [(subscription: RecurringSeries, convertedAmount: Decimal)]) {
        var total: Decimal = 0
        var conversions: [(RecurringSeries, Decimal)] = []

        for subscription in activeSubscriptions {
            // Convert amount to target currency
            let amount = NSDecimalNumber(decimal: subscription.amount).doubleValue
            let convertedAmount = await CurrencyConverter.convert(
                amount: amount,
                from: subscription.currency,
                to: targetCurrency
            ) ?? amount

            let decimalAmount = Decimal(convertedAmount)
            total += decimalAmount
            conversions.append((subscription, decimalAmount))
        }

        return (total, conversions)
    }

    // MARK: - Link Existing Transactions to Subscription

    /// Link existing transactions to a subscription by setting their recurringSeriesId.
    /// Unlike loan linking, this does NOT change the transaction type or accountId —
    /// only the recurringSeriesId is set, making the transaction appear in the
    /// subscription's transaction history.
    func linkTransactionsToSubscription(
        seriesId: String,
        transactions: [Transaction]
    ) async throws {
        guard recurringSeries.contains(where: { $0.id == seriesId }) else {
            throw TransactionStoreError.seriesNotFound
        }

        var linked: [TransactionChange] = []
        linked.reserveCapacity(transactions.count)
        for tx in transactions.sorted(by: { $0.date < $1.date }) {
            let updated = Transaction(
                id: tx.id,
                date: tx.date,
                description: tx.description,
                amount: tx.amount,
                currency: tx.currency,
                convertedAmount: tx.convertedAmount,
                type: tx.type,
                category: tx.category,
                subcategory: tx.subcategory,
                accountId: tx.accountId,
                targetAccountId: tx.targetAccountId,
                accountName: tx.accountName,
                targetAccountName: tx.targetAccountName,
                targetCurrency: tx.targetCurrency,
                targetAmount: tx.targetAmount,
                recurringSeriesId: seriesId,
                recurringOccurrenceId: tx.recurringOccurrenceId,
                createdAt: tx.createdAt,
                isOneOff: tx.isOneOff
            )
            linked.append(TransactionChange(old: tx, new: updated))
        }
        // Use apply() directly — skips validate() which would reject
        // transactions whose category was renamed/deleted since creation.
        // Safe because we only change recurringSeriesId on existing transactions.
        // One bulk event for all of them (TransactionStore+BulkMutations).
        guard !linked.isEmpty else { return }
        try await apply(TransactionEvent.bulkUpdated(linked))
    }

    /// Unlink all transactions currently linked to a subscription series.
    /// Clears `recurringSeriesId` (and `recurringOccurrenceId`) on each linked transaction.
    /// Bypasses `update()`'s recurring-guard by applying events directly.
    /// Returns the number of transactions that were unlinked.
    @discardableResult
    func unlinkAllTransactions(fromSeriesId seriesId: String) async throws -> Int {
        guard recurringSeries.contains(where: { $0.id == seriesId }) else {
            throw TransactionStoreError.seriesNotFound
        }

        let linked = transactions.filter { $0.recurringSeriesId == seriesId }
        guard !linked.isEmpty else { return 0 }

        var unlinked: [TransactionChange] = []
        unlinked.reserveCapacity(linked.count)
        for tx in linked {
            let updated = Transaction(
                id: tx.id,
                date: tx.date,
                description: tx.description,
                amount: tx.amount,
                currency: tx.currency,
                convertedAmount: tx.convertedAmount,
                type: tx.type,
                category: tx.category,
                subcategory: tx.subcategory,
                accountId: tx.accountId,
                targetAccountId: tx.targetAccountId,
                accountName: tx.accountName,
                targetAccountName: tx.targetAccountName,
                targetCurrency: tx.targetCurrency,
                targetAmount: tx.targetAmount,
                recurringSeriesId: nil,
                recurringOccurrenceId: nil,
                createdAt: tx.createdAt,
                isOneOff: tx.isOneOff
            )
            unlinked.append(TransactionChange(old: tx, new: updated))
        }
        // One bulk event (TransactionStore+BulkMutations), not an apply per row.
        try await apply(TransactionEvent.bulkUpdated(unlinked))
        return linked.count
    }
}
