//
//  RecurringTransactionGenerator.swift
//  Tenra
//
//  Created on 2026-01-27
//

import Foundation

/// Service responsible for generating recurring transactions
/// Extracted from TransactionsViewModel to improve separation of concerns
nonisolated class RecurringTransactionGenerator: @unchecked Sendable {

    // MARK: - Properties

    private let dateFormatter: DateFormatter
    private let calendar: Calendar

    // MARK: - Initialization

    init(dateFormatter: DateFormatter, calendar: Calendar = .current) {
        self.dateFormatter = dateFormatter
        self.calendar = calendar
    }

    // MARK: - Transaction Generation

    /// Generate transactions for all active recurring series
    /// - Parameters:
    ///   - series: Array of recurring series
    ///   - existingOccurrences: Array of existing occurrences to avoid duplicates
    ///   - existingTransactionIds: Set of existing transaction IDs
    ///   - transactionDaysBySeries: series id → the days ("yyyy-MM-dd") that series already
    ///     has a transaction on; they count as existing occurrences (`generateUpToNextFuture`)
    ///   - accounts: Array of accounts for resolving account names
    ///   - baseCurrency: Base currency for conversion
    ///   - horizonMonths: Number of months to generate ahead (default: 3)
    ///   - typeOf: what the series' transactions are, an income or an expense
    ///     (`TransactionStore.occurrenceType(of:)`)
    /// - Returns: Tuple of (new transactions, new occurrences)
    func generateTransactions(
        series: [RecurringSeries],
        existingOccurrences: [RecurringOccurrence],
        existingTransactionIds: Set<String>,
        transactionDaysBySeries: [String: Set<String>] = [:],
        accounts: [Account],
        baseCurrency: String,
        horizonMonths: Int = 3,
        typeOf: (RecurringSeries) -> TransactionType
    ) -> (transactions: [Transaction], occurrences: [RecurringOccurrence]) {
        let today = calendar.startOfDay(for: Date())
        guard let horizonDate = calendar.date(byAdding: .month, value: horizonMonths, to: today) else {
            return ([], [])
        }

        // Build set of existing occurrence keys: the occurrence records, and the days each
        // series already has a transaction on.
        var existingOccurrenceKeys: Set<String> = []
        for occurrence in existingOccurrences {
            existingOccurrenceKeys.insert("\(occurrence.seriesId):\(occurrence.occurrenceDate)")
        }
        for (seriesId, days) in transactionDaysBySeries {
            for day in days {
                existingOccurrenceKeys.insert("\(seriesId):\(day)")
            }
        }

        var newTransactions: [Transaction] = []
        var newOccurrences: [RecurringOccurrence] = []

        // Generate for each active series
        for activeSeries in series where activeSeries.isActive {
            let (transactions, occurrences) = generateTransactionsForSeries(
                series: activeSeries,
                type: typeOf(activeSeries),
                horizonDate: horizonDate,
                existingOccurrenceKeys: &existingOccurrenceKeys,
                existingTransactionIds: existingTransactionIds,
                accounts: accounts,
                baseCurrency: baseCurrency
            )

            newTransactions.append(contentsOf: transactions)
            newOccurrences.append(contentsOf: occurrences)
        }

        return (newTransactions, newOccurrences)
    }

    /// Generate transactions for a single recurring series
    /// - Parameters:
    ///   - series: The recurring series
    ///   - type: The type of its transactions
    ///   - horizonDate: The date to generate up to
    ///   - existingOccurrenceKeys: Set of existing occurrence keys (modified in place)
    ///   - existingTransactionIds: Set of existing transaction IDs
    ///   - accounts: Array of accounts for resolving account names
    ///   - baseCurrency: Base currency for conversion
    /// - Returns: Tuple of (transactions, occurrences) for this series
    private func generateTransactionsForSeries(
        series: RecurringSeries,
        type: TransactionType,
        horizonDate: Date,
        existingOccurrenceKeys: inout Set<String>,
        existingTransactionIds: Set<String>,
        accounts: [Account],
        baseCurrency: String
    ) -> (transactions: [Transaction], occurrences: [RecurringOccurrence]) {
        // Build accountById once — replaces O(N) `accounts.first(where:)` × 2 per occurrence
        // (typical series generates 100–1000 occurrences over horizon).
        let accountById = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        guard let startDate = dateFormatter.date(from: series.startDate) else {
            return ([], [])
        }

        // Calculate reasonable maxIterations based on frequency
        let maxIterations = calculateMaxIterations(
            series: series,
            startDate: startDate,
            horizonDate: horizonDate
        )

        var newTransactions: [Transaction] = []
        var newOccurrences: [RecurringOccurrence] = []
        var currentDate = startDate
        var occurrenceIndex = 0
        var iterationCount = 0

        while currentDate <= horizonDate && iterationCount < maxIterations {
            iterationCount += 1

            let dateString = dateFormatter.string(from: currentDate)
            let occurrenceKey = "\(series.id):\(dateString)"

            // Check if occurrence already exists
            if !existingOccurrenceKeys.contains(occurrenceKey) {
                let amountDouble = NSDecimalNumber(decimal: series.amount).doubleValue
                let transactionDate = dateFormatter.date(from: dateString) ?? Date()
                let createdAt = transactionDate.timeIntervalSince1970

                let transactionId = TransactionIDGenerator.generateID(
                    date: dateString,
                    description: series.description,
                    amount: amountDouble,
                    type: type,
                    currency: series.currency,
                    createdAt: createdAt
                )

                // Check if transaction already exists
                if !existingTransactionIds.contains(transactionId) {
                    let occurrenceId = UUID().uuidString

                    // Resolve account names — O(1) via accountById
                    let accountName = series.accountId.flatMap { accountById[$0]?.name }
                    let targetAccountName = series.targetAccountId.flatMap { accountById[$0]?.name }

                    let conversion = conversionFields(
                        amount: amountDouble,
                        series: series,
                        accountById: accountById,
                        baseCurrency: baseCurrency
                    )

                    let transaction = Transaction(
                        id: transactionId,
                        date: dateString,
                        description: series.description,
                        amount: amountDouble,
                        currency: series.currency,
                        convertedAmount: conversion.convertedAmount,
                        type: type,
                        category: series.category,
                        subcategory: series.subcategory,
                        accountId: series.accountId,
                        targetAccountId: series.targetAccountId,
                        accountName: accountName,
                        targetAccountName: targetAccountName,
                        targetCurrency: conversion.targetCurrency,
                        targetAmount: conversion.targetAmount,
                        recurringSeriesId: series.id,
                        recurringOccurrenceId: occurrenceId,
                        createdAt: createdAt
                    )

                    let occurrence = RecurringOccurrence(
                        id: occurrenceId,
                        seriesId: series.id,
                        occurrenceDate: dateString,
                        transactionId: transactionId
                    )

                    newTransactions.append(transaction)
                    newOccurrences.append(occurrence)
                    existingOccurrenceKeys.insert(occurrenceKey)
                }
            }

            // Next occurrence, anchored to the start date (RecurringDateMath) so a
            // series on the 29th-31st keeps its day instead of drifting to the 28th.
            occurrenceIndex += 1
            guard let nextDate = RecurringDateMath.occurrence(
                occurrenceIndex, start: startDate, frequency: series.frequency, calendar: calendar
            ) else {
                break
            }

            // Safety check: ensure we're moving forward in time
            if nextDate <= currentDate {
                break
            }

            currentDate = nextDate
        }

        return (newTransactions, newOccurrences)
    }

    // MARK: - Helper Methods

    /// Conversion fields of one occurrence (`TransactionConversion`): the amount in the
    /// account's currency when the series is in another, which the balance moves by.
    ///
    /// Occurrences used to store only a BASE-currency `targetAmount`, and the balance
    /// engine reads `targetAmount` in the account's currency: a USD subscription paid
    /// from a EUR account took its KZT value off the balance in euros. Without a cached
    /// rate (or without an account) nothing is stored, as before.
    private func conversionFields(
        amount: Double,
        series: RecurringSeries,
        accountById: [String: Account],
        baseCurrency: String
    ) -> TransactionConversion {
        let accountCurrency = series.accountId.flatMap { accountById[$0]?.currency } ?? series.currency
        return TransactionConversion.singleAccount(
            amount: amount,
            currency: series.currency,
            accountCurrency: accountCurrency,
            baseCurrency: baseCurrency,
            convert: TransactionConversion.cachedRate
        ) ?? TransactionConversion()
    }

    /// Calculate maximum iterations based on frequency and date range
    private func calculateMaxIterations(
        series: RecurringSeries,
        startDate: Date,
        horizonDate: Date
    ) -> Int {
        let daysBetweenStartAndHorizon = calendar.dateComponents([.day], from: startDate, to: horizonDate).day ?? 0
        guard daysBetweenStartAndHorizon > 0 else { return 1 }

        switch series.frequency {
        case .daily:
            return min(daysBetweenStartAndHorizon + 10, 10000) // Max 10000 for safety
        case .weekly:
            return min((daysBetweenStartAndHorizon / 7) + 10, 2000)
        case .monthly:
            return min((daysBetweenStartAndHorizon / 30) + 10, 500)
        case .quarterly:
            return min((daysBetweenStartAndHorizon / 90) + 10, 200)
        case .yearly:
            return min((daysBetweenStartAndHorizon / 365) + 10, 100)
        }
    }

    // MARK: - Single Next Occurrence Generation

    /// Generates all missing past occurrences + exactly 1 future occurrence for a single series.
    ///
    /// Replaces the 3-month horizon approach. Works correctly for all frequencies:
    /// - `.daily`:   fills gaps day-by-day, then 1 tomorrow
    /// - `.weekly`:  fills weekly gaps, then 1 next week
    /// - `.monthly`: fills monthly gaps, then 1 next month
    /// - `.yearly`:  fills yearly gaps (rare), then 1 next year — horizon would miss this
    ///
    /// Algorithm:
    ///   1. Find `latestOccurrenceDate` for this series in `existingOccurrences`
    ///   2. `candidateDate` = latestOccurrenceDate + step  (or series.startDate if no occurrences)
    ///   3. While candidateDate <= today AND occurrence doesn't exist → generate (backfill)
    ///   4. Generate 1 more future occurrence (candidateDate > today) → STOP
    ///
    /// Nothing is generated on or before `series.lastGeneratedDate`: a series resumed after a
    /// pause starts after the day it was resumed.
    ///
    /// A day the series already has a transaction on (`transactionDays`) counts as an
    /// existing occurrence, and the latest of those days as a resume point, like the
    /// occurrence records. The records alone were not enough: they are saved 300 ms after a
    /// change, and transaction ids hash with a per-process seed, so a series whose records
    /// were lost started over from its start date and added a second transaction on every
    /// day it already had one.
    ///
    /// - Parameters:
    ///   - type: what the series' transactions are, an income or an expense. The series does
    ///     not keep it: the store reads it from the category (`TransactionStore.occurrenceType(of:)`).
    ///   - transactionDays: the days ("yyyy-MM-dd") of the transactions already linked to
    ///     this series.
    /// - Returns: new transactions + occurrences to add. Empty if series has no valid startDate
    ///            or already has a future transaction.
    func generateUpToNextFuture(
        series: RecurringSeries,
        type: TransactionType,
        existingOccurrences: [RecurringOccurrence],
        existingTransactionIds: Set<String>,
        transactionDays: Set<String> = [],
        accounts: [Account],
        baseCurrency: String
    ) -> (transactions: [Transaction], occurrences: [RecurringOccurrence]) {
        guard series.isActive else { return ([], []) }
        guard let startDate = dateFormatter.date(from: series.startDate) else { return ([], []) }

        let today = calendar.startOfDay(for: Date())

        // Build accountById once — replaces O(N) `accounts.first(where:)` × 2 per occurrence
        let accountById = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })

        // Build fast lookup for existing occurrences of THIS series: its occurrence records
        // and the days it already has a transaction on.
        var existingOccurrenceKeys: Set<String> = []
        var occurredDays: Set<String> = transactionDays
        for occ in existingOccurrences where occ.seriesId == series.id {
            occurredDays.insert(occ.occurrenceDate)
        }
        for day in occurredDays {
            existingOccurrenceKeys.insert("\(series.id):\(day)")
        }

        // Find the latest occurrence date for this series → advance from there
        let latestOccurrenceDate: Date? = occurredDays
            .compactMap { dateFormatter.date(from: $0) }
            .max()

        // Starting candidate: the occurrence of the period after the last known one,
        // anchored to the start date. Resuming by period (not "latest + 1 month")
        // keeps month-end series on their day, and never adds a second occurrence
        // to a period whose stored occurrence drifted under the old stepping.
        var candidateIndex: Int
        if let latest = latestOccurrenceDate {
            candidateIndex = RecurringDateMath.index(
                afterPeriodOf: latest, start: startDate, frequency: series.frequency, calendar: calendar
            )
        } else {
            candidateIndex = 0
        }
        // A series resumed after a pause starts after the day it was resumed.
        if let settled = series.lastGeneratedDate.flatMap({ dateFormatter.date(from: $0) }) {
            candidateIndex = max(candidateIndex, RecurringDateMath.firstIndex(
                after: settled, start: startDate, frequency: series.frequency, calendar: calendar
            ))
        }
        guard var candidateDate = RecurringDateMath.occurrence(
            candidateIndex, start: startDate, frequency: series.frequency, calendar: calendar
        ) else {
            return ([], [])
        }

        var newTransactions: [Transaction] = []
        var newOccurrences: [RecurringOccurrence] = []
        var iterationCount = 0
        let maxIterations = 3650 // Safety cap (10 years of daily)

        while iterationCount < maxIterations {
            iterationCount += 1

            let dateString = dateFormatter.string(from: candidateDate)
            let occurrenceKey = "\(series.id):\(dateString)"

            // Skip if this occurrence already exists (shouldn't happen, but defensive)
            if existingOccurrenceKeys.contains(occurrenceKey) {
                candidateIndex += 1
                guard let next = RecurringDateMath.occurrence(
                    candidateIndex, start: startDate, frequency: series.frequency, calendar: calendar
                ), next > candidateDate else { break }
                candidateDate = next
                // If we've moved past today and skipped a future — it means future already exists
                if candidateDate > today { break }
                continue
            }

            // Build the transaction
            let amountDouble = NSDecimalNumber(decimal: series.amount).doubleValue
            let createdAt = candidateDate.timeIntervalSince1970

            let transactionId = TransactionIDGenerator.generateID(
                date: dateString,
                description: series.description,
                amount: amountDouble,
                type: type,
                currency: series.currency,
                createdAt: createdAt
            )

            if !existingTransactionIds.contains(transactionId) {
                let occurrenceId = UUID().uuidString

                let accountName = series.accountId.flatMap { accountById[$0]?.name }
                let targetAccountName = series.targetAccountId.flatMap { accountById[$0]?.name }

                let conversion = conversionFields(
                    amount: amountDouble,
                    series: series,
                    accountById: accountById,
                    baseCurrency: baseCurrency
                )

                let transaction = Transaction(
                    id: transactionId,
                    date: dateString,
                    description: series.description,
                    amount: amountDouble,
                    currency: series.currency,
                    convertedAmount: conversion.convertedAmount,
                    type: type,
                    category: series.category,
                    subcategory: series.subcategory,
                    accountId: series.accountId,
                    targetAccountId: series.targetAccountId,
                    accountName: accountName,
                    targetAccountName: targetAccountName,
                    targetCurrency: conversion.targetCurrency,
                    targetAmount: conversion.targetAmount,
                    recurringSeriesId: series.id,
                    recurringOccurrenceId: occurrenceId,
                    createdAt: createdAt
                )

                let occurrence = RecurringOccurrence(
                    id: occurrenceId,
                    seriesId: series.id,
                    occurrenceDate: dateString,
                    transactionId: transactionId
                )

                newTransactions.append(transaction)
                newOccurrences.append(occurrence)
                existingOccurrenceKeys.insert(occurrenceKey)
            }

            // If candidateDate is in the future — we just created the 1 future occurrence. Done.
            if candidateDate > today {
                break
            }

            // Advance to the next anchored occurrence
            candidateIndex += 1
            guard let next = RecurringDateMath.occurrence(
                candidateIndex, start: startDate, frequency: series.frequency, calendar: calendar
            ), next > candidateDate else { break }
            candidateDate = next
        }

        return (newTransactions, newOccurrences)
    }

    // MARK: - Future Transaction Cleanup

    /// Delete future transactions and occurrences for a series
    /// Used when regenerating transactions after series modification
    /// - Parameters:
    ///   - seriesId: The series ID
    ///   - transactions: Array of all transactions
    ///   - occurrences: Array of all occurrences
    /// - Returns: Tuple of (filtered transactions, filtered occurrences) with future items removed
    func deleteFutureTransactionsForSeries(
        seriesId: String,
        transactions: [Transaction],
        occurrences: [RecurringOccurrence]
    ) -> (transactions: [Transaction], occurrences: [RecurringOccurrence]) {
        let today = calendar.startOfDay(for: Date())

        // Filter out future transactions for this series
        let filteredTransactions = transactions.filter { transaction in
            guard transaction.recurringSeriesId == seriesId else { return true }
            guard let date = dateFormatter.date(from: transaction.date) else { return true }
            return date <= today
        }

        // Filter out future occurrences for this series
        let filteredOccurrences = occurrences.filter { occurrence in
            guard occurrence.seriesId == seriesId else { return true }
            guard let date = dateFormatter.date(from: occurrence.occurrenceDate) else { return true }
            return date <= today
        }

        return (filteredTransactions, filteredOccurrences)
    }

    // MARK: - Past Transaction Conversion

    /// Convert past recurring transactions to regular transactions
    /// This removes the recurring series ID from transactions that are in the past
    /// - Parameters:
    ///   - transactions: Array of transactions to process
    /// - Returns: Array of transactions with past recurring transactions converted to regular
    func convertPastRecurringToRegular(_ transactions: [Transaction]) -> [Transaction] {
        let today = calendar.startOfDay(for: Date())
        var result: [Transaction] = []

        for transaction in transactions {
            if let _ = transaction.recurringSeriesId,
               let transactionDate = dateFormatter.date(from: transaction.date),
               transactionDate <= today {
                // Convert to regular transaction
                let updatedTransaction = Transaction(
                    id: transaction.id,
                    date: transaction.date,
                    description: transaction.description,
                    amount: transaction.amount,
                    currency: transaction.currency,
                    convertedAmount: transaction.convertedAmount,
                    type: transaction.type,
                    category: transaction.category,
                    subcategory: transaction.subcategory,
                    accountId: transaction.accountId,
                    targetAccountId: transaction.targetAccountId,
                    accountName: transaction.accountName,
                    targetAccountName: transaction.targetAccountName,
                    recurringSeriesId: nil, // Remove series ID
                    recurringOccurrenceId: nil, // Remove occurrence ID
                    createdAt: transaction.createdAt,
                    isOneOff: transaction.isOneOff
                )
                result.append(updatedTransaction)
            } else {
                result.append(transaction)
            }
        }

        return result
    }
}
