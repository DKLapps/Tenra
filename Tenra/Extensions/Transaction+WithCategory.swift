//
//  Transaction+WithCategory.swift
//  Tenra
//

import Foundation

extension Transaction {
    /// Same transaction, different category. Every other stored field is
    /// carried over unchanged (including accountName / targetAccountName /
    /// targetCurrency / targetAmount and createdAt). The legacy `subcategory`
    /// string is cleared because it belonged to the old category.
    nonisolated func withCategory(_ category: String) -> Transaction {
        Transaction(
            id: id,
            date: date,
            description: description,
            amount: amount,
            currency: currency,
            convertedAmount: convertedAmount,
            type: type,
            category: category,
            subcategory: nil,
            accountId: accountId,
            targetAccountId: targetAccountId,
            accountName: accountName,
            targetAccountName: targetAccountName,
            targetCurrency: targetCurrency,
            targetAmount: targetAmount,
            recurringSeriesId: recurringSeriesId,
            recurringOccurrenceId: recurringOccurrenceId,
            createdAt: createdAt,
            isOneOff: isOneOff
        )
    }

    /// Same transaction, different type; every other field is carried over.
    nonisolated func withType(_ type: TransactionType) -> Transaction {
        Transaction(
            id: id,
            date: date,
            description: description,
            amount: amount,
            currency: currency,
            convertedAmount: convertedAmount,
            type: type,
            category: category,
            subcategory: subcategory,
            accountId: accountId,
            targetAccountId: targetAccountId,
            accountName: accountName,
            targetAccountName: targetAccountName,
            targetCurrency: targetCurrency,
            targetAmount: targetAmount,
            recurringSeriesId: recurringSeriesId,
            recurringOccurrenceId: recurringOccurrenceId,
            createdAt: createdAt,
            isOneOff: isOneOff
        )
    }

    /// Same transaction under a renamed category. Unlike `withCategory`, keeps
    /// the legacy `subcategory`, because a rename does not change the category's content.
    nonisolated func renamingCategory(to newName: String) -> Transaction {
        Transaction(
            id: id,
            date: date,
            description: description,
            amount: amount,
            currency: currency,
            convertedAmount: convertedAmount,
            type: type,
            category: newName,
            subcategory: subcategory,
            accountId: accountId,
            targetAccountId: targetAccountId,
            accountName: accountName,
            targetAccountName: targetAccountName,
            targetCurrency: targetCurrency,
            targetAmount: targetAmount,
            recurringSeriesId: recurringSeriesId,
            recurringOccurrenceId: recurringOccurrenceId,
            createdAt: createdAt,
            isOneOff: isOneOff
        )
    }

    /// Same transaction, marked as a one-off purchase or no longer one.
    nonisolated func withOneOff(_ isOneOff: Bool) -> Transaction {
        Transaction(
            id: id,
            date: date,
            description: description,
            amount: amount,
            currency: currency,
            convertedAmount: convertedAmount,
            type: type,
            category: category,
            subcategory: subcategory,
            accountId: accountId,
            targetAccountId: targetAccountId,
            accountName: accountName,
            targetAccountName: targetAccountName,
            targetCurrency: targetCurrency,
            targetAmount: targetAmount,
            recurringSeriesId: recurringSeriesId,
            recurringOccurrenceId: recurringOccurrenceId,
            createdAt: createdAt,
            isOneOff: isOneOff
        )
    }
}
