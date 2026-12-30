//
//  TransactionAddCoordinator.swift
//  Tenra
//
//  Coordinator for TransactionAddModal.
//  Handles transaction creation with form validation and currency conversion.
//

import Foundation
import SwiftUI

@Observable
@MainActor
final class TransactionAddCoordinator {

    // MARK: - Dependencies

    @ObservationIgnored let transactionsViewModel: TransactionsViewModel
    @ObservationIgnored let categoriesViewModel: CategoriesViewModel
    @ObservationIgnored let accountsViewModel: AccountsViewModel

    @ObservationIgnored private let transactionStore: TransactionStore

    // MARK: - State

    var formData: TransactionFormData
    /// The amount came filled in, in its own currency (a sale's price): an account in another
    /// currency converts it rather than taking the account's currency.
    @ObservationIgnored private let keepsCurrency: Bool
    /// What the form opened with.
    @ObservationIgnored private let opened: Entry

    /// What the person typed or picked. Not the account, its currency or the day: the account is
    /// Tenra's suggestion that arrives after the form opens and the cards pick by scrolling, and
    /// the date buttons save (beside "Save" the day is one tap to pick again).
    private struct Entry: Equatable {
        let amount: Decimal?
        let description: String
        let subcategoryIds: Set<String>
        let recurring: RecurringOption
        let linkedMerchant: String?

        init(_ form: TransactionFormData) {
            amount = FormInput.amount(form.amountText)
            description = form.description.trimmingCharacters(in: .whitespacesAndNewlines)
            subcategoryIds = form.subcategoryIds
            recurring = form.recurring
            linkedMerchant = form.linkedMerchant
        }
    }

    /// Whether closing without saving would lose something.
    var hasUnsavedInput: Bool { Entry(formData) != opened }

    // MARK: - Initialization

    init(
        category: String,
        type: TransactionType,
        currency: String,
        transactionsViewModel: TransactionsViewModel,
        categoriesViewModel: CategoriesViewModel,
        accountsViewModel: AccountsViewModel,
        transactionStore: TransactionStore,
        subcategoryIds: Set<String> = [],
        prefill: TransactionAddModal.Prefill? = nil
    ) {
        var formData = TransactionFormData(
            category: category,
            type: type,
            currency: currency,
            suggestedAccountId: nil  // Will be computed in onAppear
        )
        // Picked up front: an asset's rent goes in with the subcategories its link counts.
        formData.subcategoryIds = subcategoryIds
        // An asset's sale money: its amount, day and description, in the sale's currency.
        if let prefill {
            formData.amountText = AmountInputFormatting.bindingString(for: prefill.amount)
            formData.selectedDate = prefill.date
            formData.description = prefill.description
        }
        self.formData = formData
        self.opened = Entry(formData)
        self.keepsCurrency = prefill != nil

        self.transactionsViewModel = transactionsViewModel
        self.categoriesViewModel = categoriesViewModel
        self.accountsViewModel = accountsViewModel
        self.transactionStore = transactionStore
    }

    // MARK: - Public Methods

    /// Compute suggested account ID asynchronously.
    /// Only regular accounts are eligible — loan/deposit accounts are technical
    /// containers and never offered as the source for a new income/expense/transfer.
    func suggestedAccountId() async -> String? {
        let suggested = accountsViewModel.suggestedAccount(
            forCategory: formData.category,
            transactions: transactionsViewModel.allTransactions,
            amount: formData.amountDouble
        )
        if let suggested, !suggested.isLoan, !suggested.isDeposit {
            return suggested.id
        }
        return accountsViewModel.regularAccounts.first?.id
    }

    /// Get regular accounts (no loans / deposits) sorted by manual order, then by balance.
    /// This is the picker source for income/expense/transfer creation flows.
    func rankedAccounts() -> [Account] {
        guard let balanceCoordinator = accountsViewModel.balanceCoordinator else {
            return accountsViewModel.regularAccounts.sortedByOrder()
        }

        let balances = balanceCoordinator.balances

        return accountsViewModel.regularAccounts.sorted { account1, account2 in
            // 1. PRIORITY: Manual order
            if let order1 = account1.order, let order2 = account2.order {
                return order1 < order2
            }
            if account1.order != nil { return true }
            if account2.order != nil { return false }

            // 2. Higher balance first (for accounts without manual order)
            let balance1 = balances[account1.id] ?? 0
            let balance2 = balances[account2.id] ?? 0
            return balance1 > balance2
        }
    }

    /// Get available subcategories for current category
    func availableSubcategories() -> [Subcategory] {
        // O(1) via categoryIdByName.
        guard let categoryId = categoriesViewModel.transactionStore?
                .categoryIdByName[formData.category.lowercased()] else {
            return []
        }
        return categoriesViewModel.getSubcategoriesForCategory(categoryId)
    }

    /// What `account`'s balance becomes once this income or expense is saved, in the account's
    /// currency. Nil with nothing typed, without a rate for the currency the amount is in, and for
    /// a future date, which leaves the balance as it is until that day.
    func balanceAfter(
        of account: Account,
        from balance: Double,
        convert: (Double, String, String) -> Double? = { CurrencyConverter.convertSync(amount: $0, from: $1, to: $2) }
    ) -> Double? {
        guard let typed = formData.amountDouble, typed > 0,
              Calendar.current.startOfDay(for: formData.selectedDate) <= Calendar.current.startOfDay(for: .now),
              let amount = formData.currency == account.currency
                  ? typed
                  : convert(typed, formData.currency, account.currency)
        else { return nil }
        switch formData.type {
        case .expense: return balance - amount
        case .income: return balance + amount
        default: return nil
        }
    }

    /// Update currency when account selection changes
    func updateCurrencyForSelectedAccount() {
        guard !keepsCurrency, let accountId = formData.accountId,
              let account = accountsViewModel.accounts.first(where: { $0.id == accountId }) else {
            return
        }

        formData.currency = account.currency
    }

    /// Save transaction
    func save() async -> ValidationResult {
        let accounts = accountsViewModel.accounts

        // Step 1: Validate form data
        let validationResult = validate(accounts: accounts)
        guard validationResult.isValid else {
            return validationResult
        }

        guard let account = accounts.first(where: { $0.id == formData.accountId }) else {
            return ValidationResult(isValid: false, errors: [.accountNotFound])
        }

        // Step 2: Conversion fields (TransactionConversion): the amount in the account's
        // currency when it differs, which the balance moves by, and the equivalent the row
        // shows. `convertedAmount` used to hold the BASE-currency value instead, and a
        // missing rate saved the raw foreign amount; now it refuses the save. Checked
        // before the recurring branch too: its occurrences convert from the same cache.
        guard let conversion = await conversionFields(account: account) else {
            return ValidationResult(
                isValid: false,
                errors: [.custom(String(localized: "currency.error.conversionFailed"))]
            )
        }

        // Step 3: Handle recurring series if enabled
        if case .frequency = formData.recurring {
            let createdSeriesId: String?
            do {
                createdSeriesId = try await createRecurringSeriesWithSubcategories()
            } catch {
                ProductAnalytics.shared.error(.transactionAdd, error, reason: "series")
                return ValidationResult(isValid: false, errors: [.custom(error.localizedDescription)])
            }
            // The generator creates occurrences for ALL dates (past, today, future).
            // Never fall through to add a separate individual transaction — it would
            // duplicate today's generated occurrence (which already carries a recurring badge).
            if formData.linkedMerchant != nil, let createdSeriesId {
                linkMerchant(toTransactionIds: transactionStore.transactions
                    .filter { $0.recurringSeriesId == createdSeriesId }
                    .map(\.id))
            }
            RatingPromptService.shared.recordTransactionAdded()
            return .valid
        }

        // Step 4: Create and add transaction via TransactionStore
        let transaction = createTransaction(conversion: conversion)

        let createdTransaction: Transaction
        do {
            createdTransaction = try await transactionStore.add(transaction)
        } catch {
            ProductAnalytics.shared.error(.transactionAdd, error)
            return ValidationResult(isValid: false, errors: [.custom(error.localizedDescription)])
        }

        // Step 5: Link subcategories if any selected
        if !formData.subcategoryIds.isEmpty {
            linkSubcategories(toTransactionIds: [createdTransaction.id])
        }
        linkMerchant(toTransactionIds: [createdTransaction.id])

        RatingPromptService.shared.recordTransactionAdded()
        return .valid
    }

    // MARK: - Private Methods

    /// The merchant picked in the form, unless the description names it itself
    /// (`TransactionMerchant`). Occurrences a series generates later are not linked.
    private func linkMerchant(toTransactionIds transactionIds: [String]) {
        guard let merchant = formData.linkedMerchant, !transactionIds.isEmpty,
              let link = TransactionMerchant.link(for: merchant, description: formData.description) else { return }
        TransactionMerchant.setLink(link, for: transactionIds)
    }

    /// Creates a recurring series and links any selected subcategories to ALL generated transactions.
    /// Uses `await transactionStore.createSeries()` directly so that generated transactions
    /// are already in the store when we call `linkSubcategories(toTransactionIds:)`.
    @discardableResult
    private func createRecurringSeriesWithSubcategories() async throws -> String? {
        guard case .frequency(let freq) = formData.recurring else { return nil }

        let series = RecurringSeries(
            amount: formData.parsedAmount!,
            currency: formData.currency,
            category: formData.category,
            subcategory: nil,
            description: formData.description,
            accountId: formData.accountId!,
            targetAccountId: nil,
            frequency: freq,
            startDate: DateFormatters.dateFormatter.string(from: formData.selectedDate)
        )

        // Await full series creation — generator runs synchronously inside createSeries,
        // so all transactions (backfill + 1 future) are in transactionStore.transactions after this.
        try await transactionStore.createSeries(series, type: formData.type)

        // Link selected subcategories to every generated transaction
        guard !formData.subcategoryIds.isEmpty else { return series.id }

        let generatedTransactions = transactionStore.transactions.filter {
            $0.recurringSeriesId == series.id
        }
        // One batch for every occurrence: one link-table write and one usage-stats rebuild,
        // not one per occurrence (seconds for a back-dated series).
        linkSubcategories(toTransactionIds: generatedTransactions.map(\.id))
        return series.id
    }

    private func createTransaction(conversion: TransactionConversion) -> Transaction {
        Transaction(
            id: "",
            date: DateFormatters.dateFormatter.string(from: formData.selectedDate),
            description: formData.description,
            amount: formData.amountDouble!,
            currency: formData.currency,
            convertedAmount: conversion.convertedAmount,
            type: formData.type,
            category: formData.category,
            subcategory: nil,
            accountId: formData.accountId!,
            targetAccountId: nil,
            targetCurrency: conversion.targetCurrency,
            targetAmount: conversion.targetAmount,
            recurringSeriesId: nil,
            recurringOccurrenceId: nil,
            createdAt: Date().timeIntervalSince1970
        )
    }

    private func linkSubcategories(toTransactionIds transactionIds: [String]) {
        guard !transactionIds.isEmpty else { return }
        // First, ensure subcategories are linked to the category — O(1) via index.
        if let categoryId = categoriesViewModel.transactionStore?
            .categoryIdByName[formData.category.lowercased()] {
            for subcategoryId in formData.subcategoryIds {
                categoriesViewModel.linkSubcategoryToCategory(
                    subcategoryId: subcategoryId,
                    categoryId: categoryId
                )
            }
        }

        // Then link the subcategories to the transactions, in one write.
        let subcategoryIds = Array(formData.subcategoryIds)
        if transactionIds.count == 1 {
            categoriesViewModel.linkSubcategoriesToTransaction(
                transactionId: transactionIds[0],
                subcategoryIds: subcategoryIds
            )
        } else {
            var links: [String: [String]] = [:]
            for id in transactionIds { links[id] = subcategoryIds }
            categoriesViewModel.batchLinkSubcategoriesToTransaction(links)
        }
    }

    // MARK: - Validation & Conversion

    private func validate(accounts: [Account]) -> ValidationResult {
        var errors: [ValidationError] = []

        // Validate amount
        guard let decimalAmount = formData.parsedAmount else {
            errors.append(.invalidAmount)
            return .invalid(errors)
        }

        guard decimalAmount > 0 else {
            errors.append(.amountMustBePositive)
            return .invalid(errors)
        }

        guard AmountFormatter.validate(decimalAmount) else {
            errors.append(.amountExceedsMaximum)
            return .invalid(errors)
        }

        // Validate account selection
        guard let accountId = formData.accountId else {
            errors.append(.accountNotSelected)
            return .invalid(errors)
        }

        // Validate account exists
        guard accounts.contains(where: { $0.id == accountId }) else {
            errors.append(.accountNotFound)
            return .invalid(errors)
        }

        return .valid
    }

    /// Conversion fields for the new transaction on `account`, nil when the amount must be
    /// converted into the account's currency and no rate can be had (cache, then network).
    private func conversionFields(account: Account) async -> TransactionConversion? {
        guard let amount = formData.amountDouble else { return nil }
        let currency = formData.currency
        let baseCurrency = transactionsViewModel.appSettings.baseCurrency

        func fields() -> TransactionConversion? {
            TransactionConversion.singleAccount(
                amount: amount,
                currency: currency,
                accountCurrency: account.currency,
                baseCurrency: baseCurrency,
                convert: TransactionConversion.cachedRate
            )
        }

        if let cached = fields(),
           !TransactionConversion.lacksEquivalent(cached, currency: currency, baseCurrency: baseCurrency) {
            return cached
        }
        await TransactionConversion.loadRates(Set([currency, account.currency, baseCurrency]))
        return fields()
    }

}
