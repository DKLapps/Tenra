//
//  AgentDrafts.swift
//  Tenra
//
//  What the assistant prepares to write (docs/domains/assistant.md §3, "write only through a
//  draft"). A draft tool resolves the model's operations against the user's accounts and
//  categories and files them here under a draft id; nothing is saved until the person taps
//  Save on the confirm card. Saving goes through the app's own write paths
//  (`TransactionDraftService.commit` for income and expenses, `TransactionStore.add` with the
//  transfer fields of `TransactionConversion` for transfers, `CategoriesViewModel.setBudget`
//  for budgets, `SubscriptionCreationService.create` for subscriptions and regular payments,
//  `AgentMemory.apply` for a fact to remember, GoalStore and DebtStore for a goal, money put
//  towards it, a debt and a repayment, AssetStore for an asset and its valuation), and Undo
//  takes back what was saved: deletes the transactions or the series with what it generated,
//  puts the previous budget or fact back, deletes the goal, the debt, the asset or the entry.
//  A change to a saved income or expense and a deletion (FinanceToolkit+Changes) go through
//  `TransactionStore.update` and `delete`; Undo puts the record back as it was, with its
//  subcategories.
//
//  Before Save the person can change an income or an expense on the card (the voice
//  confirmation form, AgentDraftEditor); the next question tells the model what the draft
//  holds now (`<draft_status>`, AssistantViewModel).
//
//  Drafts live in memory while the app runs; a new chat clears them. A thread kept across
//  launches (AgentThreadStore) comes back without its drafts: their cards show nothing.
//

import Foundation
import Observation

/// One operation of a draft.
enum AgentDraftOperation: Equatable {
    /// Income or expense, resolved by `TransactionDraftService.makeDraft`.
    case single(TransactionDraft)
    case transfer(AgentTransferDraft)
    case budget(AgentBudgetDraft)
    case recurring(AgentRecurringDraft)
    /// A fact to remember, change or forget (AgentMemory).
    case fact(AgentFactDraft)
    /// A new savings goal (GoalStore).
    case goal(SavingsGoal)
    /// Money put towards a goal that has no account (GoalStore).
    case goalContribution(goalId: String, GoalContribution)
    /// A new personal debt (DebtStore; Tenra Pro).
    case debt(PersonalDebt)
    /// Money back on a debt (DebtStore).
    case debtRepayment(debtId: String, DebtRepayment)
    /// A new asset (AssetStore; Tenra Pro).
    case asset(Asset)
    /// What an asset is worth on a day (AssetStore).
    case assetValuation(assetId: String, AssetValuation)
    /// A saved income or expense with new fields (FinanceToolkit+Changes).
    case transactionEdit(AgentTransactionEdit)
    /// A saved income or expense to delete.
    case transactionDelete(Transaction)
    /// A goal with a new name, target or deadline (FinanceToolkit+PlanChanges).
    case goalChange(before: SavingsGoal, after: SavingsGoal)
    /// A debt with a new due date or note, or settled.
    case debtChange(before: PersonalDebt, after: PersonalDebt)
    /// A subscription to pause or resume; the series as it is, for the card.
    case subscriptionState(series: RecurringSeries, pause: Bool)
    /// A captured payment on review that is right as it was guessed (FinanceToolkit+Review).
    case reviewConfirm(Transaction)
    /// A category with a new name, folded into another one, or deleted unused
    /// (FinanceToolkit+Categories). `records` is how many the merge moves, for the card.
    case categoryRename(before: CustomCategory, name: String)
    case categoryMerge(from: CustomCategory, into: CustomCategory, records: Int)
    case categoryDelete(CustomCategory)
    /// A one-off reminder, the evening spending reminder, an account's name or place in the
    /// total (FinanceToolkit+Actions).
    case reminder(AgentReminder)
    case spendingReminder(AgentSpendingReminderState)
    case accountChange(before: Account, after: Account)
    /// What the person asked Ten to tell the developer (`POST /v1/feedback`, source `chat`).
    case feedback(text: String, mood: AgentFeedbackMessage.Mood?)
    /// The expense category a merchant's payments get from now on, and points of one brand
    /// joined into one merchant (FinanceToolkit+Merchants).
    case merchantRule(merchant: String, category: CustomCategory)
    case merchantBrand(merchants: [String], name: String?)
    /// An everyday account set to the balance the bank shows (FinanceToolkit+Accounts).
    case balanceCorrection(account: Account, from: Double, to: Double)
    /// A subcategory in a category (made when it is new), and the records tagged with it.
    case subcategoryTag(category: CustomCategory, name: String, transactionIds: [String])
    /// A new category, for records moved into it in the same plan (FinanceToolkit+ChangePlan).
    case categoryCreate(CustomCategory)
}

/// A subscription or a regular payment, as the series it will become (it starts on its next
/// charge).
struct AgentRecurringDraft: Equatable {
    var series: RecurringSeries
    /// The account was not named: the card says so.
    var accountGuessed = false
}

struct AgentTransferDraft: Equatable {
    var fromAccountId: String
    var toAccountId: String
    var amount: Double
    var currency: String
    /// What leaves the source and what reaches the target, in their currencies.
    var conversion: TransactionConversion
    var date: Date
    var note: String
    /// The person named only the target: the source is the one their transfers into it
    /// usually come from, marked on the card.
    var sourceGuessed = false
}

/// A new or changed budget of an expense category (amounts in the base currency, as budgets
/// are kept).
struct AgentBudgetDraft: Equatable {
    var categoryId: String
    var amount: Double
    var period: CustomCategory.BudgetPeriod
    /// The budget before, for the card and for Undo; nil when the category had none.
    var previousAmount: Double?
    var previousPeriod: CustomCategory.BudgetPeriod
}

/// What saving an operation wrote, for Undo.
enum AgentSavedRecord: Equatable {
    case transaction(Transaction)
    case budget(AgentBudgetDraft)
    /// A series id.
    case series(String)
    case fact(AgentFactChange)
    /// A goal id.
    case goal(String)
    case goalContribution(goalId: String, contributionId: String)
    /// A debt id.
    case debt(String)
    case debtRepayment(debtId: String, repaymentId: String)
    /// An asset id.
    case asset(String)
    case assetValuation(assetId: String, valuationId: String)
    /// A record that was changed: what it was, and the subcategories it had.
    case transactionEdited(before: Transaction, subcategoryIds: [String])
    /// A record that was deleted, and the subcategories it had.
    case transactionDeleted(Transaction, subcategoryIds: [String])
    /// A goal that was changed: what it was.
    case goalChanged(before: SavingsGoal)
    /// A debt that was changed: what it was.
    case debtChanged(before: PersonalDebt)
    /// A subscription that was paused (true) or resumed (false).
    case subscriptionState(seriesId: String, paused: Bool)
    /// A payment confirmed; nil when it was no longer on review by the time of Save.
    case reviewConfirmed(AgentReviewUndo?)
    case categoryRenamed(before: CustomCategory)
    case categoryDeleted(CustomCategory, subcategoryIds: [String])
    case categoryMerged(AgentCategoryMergeUndo)
    case subcategoryTagged(AgentSubcategoryUndo)
    case categoryCreated(CustomCategory)
    case balanceCorrected(accountId: String, previous: Double)
    case merchantRuleSet(AgentMerchantRuleUndo)
    /// Words that went to the developer: they cannot be taken back.
    case feedbackSent
    case reminderSet(AgentReminder)
    case spendingReminderSet(previous: AgentSpendingReminderState)
    case accountChanged(before: Account)
    case merchantBranded(groupId: String)
}

enum AgentDraftError: Error {
    /// The category was deleted between the draft and Save.
    case categoryGone
    /// The goal, the debt or the asset was deleted between the draft and Save, or there is
    /// nowhere to keep it.
    case planGone
    /// A new debt or asset needs Tenra Pro, and it ended between the draft and Save.
    case needsPro
    /// The repayment is more than what is left on the debt: another one was saved after the draft.
    case overRepayment
    /// The record was changed or deleted between the draft and Save.
    case recordChanged
    /// Words for the developer, and nowhere to send them (no server, no App Attest).
    case noFeedbackChannel
}

struct AgentDraft: Equatable, Identifiable {
    let id: String
    var operations: [AgentDraftOperation]
    /// Several changes on one card, each with its reason and a tick (`propose_changes`).
    var plan: AgentChangePlan?
}

/// A set of changes the person ticks through on one card (`propose_changes`,
/// docs/plans/2026-12-10-ten-full-agent.md §5.2). Each change is a run of the draft's
/// operations; Save writes the ticked ones in order, Undo takes them all back.
struct AgentChangePlan: Equatable {
    enum Kind: String, Equatable {
        case rename, merge, toSubcategory = "to_subcategory", delete, moveMerchant = "move_merchant"
        case addSubcategory = "add_subcategory", newCategory = "new_category"
    }

    struct Change: Equatable, Identifiable {
        /// 1, 2, … as the model and the card number them.
        let id: Int
        let kind: Kind
        /// The category or the merchant the change is about.
        let subject: String
        /// The category it goes to, or the new name.
        let target: String?
        /// The records it moves or tags.
        let records: Int
        /// The category's budget goes with it (a merge).
        let budgetLost: Bool
        /// Why, in one line, in the person's language.
        let reason: String
        /// The draft's operations this change is made of.
        let operations: Range<Int>
    }

    var changes: [Change]
    /// The changes the person unticked.
    var excluded: Set<Int> = []

    var includedCount: Int { changes.filter { !excluded.contains($0.id) }.count }

    /// The operations Save writes: the ticked changes', in order.
    func includedOperations(of operations: [AgentDraftOperation]) -> [AgentDraftOperation] {
        changes.filter { !excluded.contains($0.id) }.flatMap { change in
            change.operations.compactMap { operations.indices.contains($0) ? operations[$0] : nil }
        }
    }
}

enum AgentDraftState: Equatable {
    case pending
    case saving
    /// What was written, for Undo.
    case saved([AgentSavedRecord])
    case undone
    case failed
}

@Observable
final class AgentDraftBook {
    /// The app's write paths, swapped for fakes in tests.
    struct Writer {
        var save: @MainActor (AgentDraftOperation) async throws -> AgentSavedRecord
        var undo: @MainActor (AgentSavedRecord) async throws -> Void
    }

    private(set) var drafts: [String: AgentDraft] = [:]
    private(set) var states: [String: AgentDraftState] = [:]
    /// The drafts the person changed on the card.
    private(set) var edited: Set<String> = []
    /// The drafts the phone made from a message without the model (AgentFastPath), with that
    /// message, for the model to hear about.
    private(set) var madeOnPhone: [String: String] = [:]

    @ObservationIgnored private let writer: Writer
    @ObservationIgnored private var sequence = 0

    init(writer: Writer) {
        self.writer = writer
    }

    /// Files a draft and returns its id (`draft_1`, `draft_2`, … within the thread).
    /// - Parameter message: the person's message, for a draft the phone made without the model.
    func add(_ operations: [AgentDraftOperation], plan: AgentChangePlan? = nil, madeOnPhoneFrom message: String? = nil) -> String {
        sequence += 1
        let id = "draft_\(sequence)"
        drafts[id] = AgentDraft(id: id, operations: operations, plan: plan)
        states[id] = .pending
        if let message { madeOnPhone[id] = message }
        count(id, .prepared)
        return id
    }

    /// The usage count of a card and what became of it (`ten_draft`): its kind, never its content.
    private func count(_ id: String, _ status: UsageTenDraftStatus) {
        guard let draft = drafts[id] else { return }
        let kind = UsageTenDraftKind.of(draft.operations, isPlan: draft.plan != nil, madeOnPhone: madeOnPhone[id] != nil)
        UsageEvents.shared.count(.tenDraft(kind, status))
    }

    /// Saves every operation of the draft, or none: a failure part-way deletes what was saved.
    func save(_ id: String) async {
        guard let draft = drafts[id], states[id] == .pending || states[id] == .failed else { return }
        // A plan with every change unticked has nothing to save.
        if let plan = draft.plan, plan.includedCount == 0 { return }
        let operations = draft.plan.map { $0.includedOperations(of: draft.operations) } ?? draft.operations
        states[id] = .saving
        var saved: [AgentSavedRecord] = []
        do {
            for operation in operations {
                // A record this card makes is Ten's (`entry_method`).
                UsageEvents.shared.expectEntry(.ten)
                saved.append(try await writer.save(operation))
            }
            states[id] = .saved(saved)
            count(id, .saved)
        } catch {
            for record in saved.reversed() {
                try? await writer.undo(record)
            }
            states[id] = .failed
            count(id, .failed)
        }
    }

    /// The person changed one operation on the card. Only a draft not saved yet changes; one
    /// that failed to save is ready to try again.
    @discardableResult
    func replace(_ id: String, at index: Int, with operation: AgentDraftOperation) -> Bool {
        guard var draft = drafts[id], draft.operations.indices.contains(index),
              states[id] == .pending || states[id] == .failed else { return false }
        draft.operations[index] = operation
        drafts[id] = draft
        states[id] = .pending
        if edited.insert(id).inserted { count(id, .edited) }
        return true
    }

    /// The person ticked or unticked one change of a plan. Only a draft not saved yet changes.
    func setIncluded(_ included: Bool, change: Int, in id: String) {
        guard var draft = drafts[id], var plan = draft.plan, plan.changes.contains(where: { $0.id == change }),
              states[id] == .pending || states[id] == .failed else { return }
        if included { plan.excluded.remove(change) } else { plan.excluded.insert(change) }
        draft.plan = plan
        drafts[id] = draft
    }

    /// Takes back what the draft saved.
    func undo(_ id: String) async {
        guard case .saved(let saved) = states[id] else { return }
        states[id] = .saving
        do {
            for record in saved.reversed() {
                try await writer.undo(record)
            }
            states[id] = .undone
            count(id, .undone)
        } catch {
            states[id] = .saved(saved)
        }
    }

    /// A kept thread came back: new drafts number on from its last one, so a draft id in its
    /// history never names a new draft.
    func continueNumbering(after last: Int) {
        sequence = max(sequence, last)
    }

    /// A new chat: the drafts go with the thread.
    func clear() {
        drafts = [:]
        states = [:]
        edited = []
        madeOnPhone = [:]
        sequence = 0
    }
}

/// What edits of payments on review taught, kept for their Undo (AgentDraftBook.Writer.app).
private final class ReviewUndoBox {
    var byId: [String: AgentReviewUndo] = [:]
}

extension AgentDraftBook.Writer {
    /// Writes as the rest of the app does: the voice and Siri path for income and expenses,
    /// the store's transfer for transfers, the categories' budget call for budgets, the
    /// assistant's memory for facts, the goal and debt stores for those. Undo deletes a
    /// transaction as it is now (it may have been edited since) and puts the previous budget or
    /// fact back.
    static func app(
        store: TransactionStore,
        categoriesViewModel: CategoriesViewModel,
        memory: AgentMemory = .shared,
        goals: GoalStore? = nil,
        debts: DebtStore? = nil,
        assets: AssetStore? = nil,
        accountsViewModel: AccountsViewModel? = nil,
        feedback: AgentFeedbackTransport? = nil,
        isPro: @escaping () -> Bool = { true }
    ) -> Self {
        // The account shows `balance`: its starting balance takes the difference, as when the
        // balance is edited on the account's screen.
        func setBalance(_ balance: Double, of accountId: String) throws {
            guard let accountsViewModel, var account = store.accounts.first(where: { $0.id == accountId }),
                  !account.isLoan, !account.isDeposit else { throw AgentDraftError.recordChanged }
            account.initialBalance = balance
            accountsViewModel.updateAccount(account)
        }
        // What an edit of a payment on review taught, by transaction id, for its Undo.
        let editedReviews = ReviewUndoBox()
        return Self(
            save: { operation in
                switch operation {
                case .merchantRule, .merchantBrand:
                    return try Self.saveMerchantChange(operation, store: store)
                case .reminder(let reminder):
                    try await AgentReminderCenter.schedule(reminder)
                    return .reminderSet(reminder)
                case .spendingReminder(let state):
                    let defaults = UserDefaults.standard
                    let previous = AgentSpendingReminderState(on: SpendingReminder.isEnabled(defaults: defaults), minutes: SpendingReminder.minutes(defaults: defaults))
                    defaults.set(state.minutes, forKey: SpendingReminder.minutesKey)
                    await SpendingReminder.setEnabled(state.on, defaults: defaults)
                    return .spendingReminderSet(previous: previous)
                case .accountChange(let before, let after):
                    guard let accountsViewModel, store.accounts.first(where: { $0.id == before.id }) == before else { throw AgentDraftError.recordChanged }
                    accountsViewModel.updateAccount(after)
                    return .accountChanged(before: before)
                case .feedback(let text, let mood):
                    guard let feedback else { throw AgentDraftError.noFeedbackChannel }
                    try await feedback.feedback(AgentFeedbackMessage(text: text, mood: mood, source: .chat))
                    return .feedbackSent
                case .balanceCorrection(let account, let from, let to):
                    // The card showed what the account had: it must still have it.
                    let current = store.balanceCoordinator.balances[account.id] ?? account.balance
                    guard abs(current - from) < 0.01 else { throw AgentDraftError.recordChanged }
                    try setBalance(to, of: account.id)
                    return .balanceCorrected(accountId: account.id, previous: from)
                case .categoryRename, .categoryMerge, .categoryDelete, .subcategoryTag, .categoryCreate:
                    return try Self.saveCategoryChange(operation, store: store, categoriesViewModel: categoriesViewModel)
                case .reviewConfirm(let transaction):
                    guard let current = store.transactionById[transaction.id], current == transaction else { throw AgentDraftError.recordChanged }
                    return .reviewConfirmed(AgentReviewConfirm.confirm(current, categoriesViewModel: categoriesViewModel))
                case .single(let draft):
                    return .transaction(try await TransactionDraftService.commit(draft, store: store, categoriesViewModel: categoriesViewModel))
                case .budget(let budget):
                    guard let category = store.categoryById[budget.categoryId] else { throw AgentDraftError.categoryGone }
                    categoriesViewModel.setBudget(for: budget.categoryId, amount: budget.amount, period: budget.period, resetDay: category.budgetResetDay)
                    return .budget(budget)
                case .recurring(let recurring):
                    try await SubscriptionCreationService.create(recurring.series, store: store, categoriesViewModel: categoriesViewModel)
                    return .series(recurring.series.id)
                case .fact(let fact):
                    return .fact(try await memory.apply(fact))
                case .goal, .goalContribution, .debt, .debtRepayment, .asset, .assetValuation, .goalChange, .debtChange:
                    return try await Self.savePlan(operation, goals: goals, debts: debts, assets: assets, isPro: isPro)
                case .subscriptionState(let series, let pause):
                    // Still there, and still in the state the card showed.
                    guard let current = store.recurringSeries.first(where: { $0.id == series.id }),
                          (current.subscriptionStatus == .paused) != pause else { throw AgentDraftError.recordChanged }
                    if pause {
                        try await store.pauseSubscription(id: series.id)
                    } else {
                        try await store.resumeSubscription(id: series.id)
                    }
                    return .subscriptionState(seriesId: series.id, paused: pause)
                case .transactionEdit(let edit):
                    // The card showed what was there: it must still be there.
                    guard store.transactionById[edit.before.id] == edit.before else { throw AgentDraftError.recordChanged }
                    let subcategoryIds = categoriesViewModel.getSubcategoriesForTransaction(edit.before.id).map(\.id)
                    try await store.update(edit.after)
                    // A subcategory belongs to its category: a new category drops the links.
                    if edit.after.category != edit.before.category, !subcategoryIds.isEmpty {
                        categoriesViewModel.linkSubcategoriesToTransaction(transactionId: edit.before.id, subcategoryIds: [])
                    }
                    // A captured payment fixed here is looked at: as saving it in the edit screen.
                    editedReviews.byId[edit.before.id] = AgentReviewConfirm.confirm(
                        edit.after,
                        editedFrom: edit.before,
                        previousSubcategoryIds: Set(subcategoryIds),
                        categoriesViewModel: categoriesViewModel
                    )
                    return .transactionEdited(before: edit.before, subcategoryIds: subcategoryIds)
                case .transactionDelete(let transaction):
                    guard let current = store.transactionById[transaction.id], current == transaction else { throw AgentDraftError.recordChanged }
                    let subcategoryIds = categoriesViewModel.getSubcategoriesForTransaction(transaction.id).map(\.id)
                    try await store.delete(current)
                    return .transactionDeleted(current, subcategoryIds: subcategoryIds)
                case .transfer(let transfer):
                    return .transaction(try await store.add(Transaction(
                        id: "",
                        date: DateFormatters.dateFormatter.string(from: transfer.date),
                        description: transfer.note,
                        amount: transfer.amount,
                        currency: transfer.currency,
                        convertedAmount: transfer.conversion.convertedAmount,
                        type: .internalTransfer,
                        category: TransactionType.transferCategoryName,
                        accountId: transfer.fromAccountId,
                        targetAccountId: transfer.toAccountId,
                        targetCurrency: transfer.conversion.targetCurrency ?? transfer.currency,
                        targetAmount: transfer.conversion.targetAmount ?? transfer.amount
                    )))
                }
            },
            undo: { record in
                switch record {
                case .merchantRuleSet, .merchantBranded:
                    Self.undoMerchantChange(record)
                case .feedbackSent:
                    break
                case .reminderSet(let reminder):
                    AgentReminderCenter.cancel(reminder)
                case .spendingReminderSet(let previous):
                    UserDefaults.standard.set(previous.minutes, forKey: SpendingReminder.minutesKey)
                    await SpendingReminder.setEnabled(previous.on)
                case .accountChanged(let before):
                    guard let accountsViewModel, var current = store.accounts.first(where: { $0.id == before.id }) else { return }
                    current.name = before.name
                    current.includeInBalance = before.includeInBalance
                    accountsViewModel.updateAccount(current)
                case .balanceCorrected(let accountId, let previous):
                    try? setBalance(previous, of: accountId)
                case .categoryRenamed, .categoryDeleted, .categoryMerged, .subcategoryTagged, .categoryCreated:
                    Self.undoCategoryChange(record, store: store, categoriesViewModel: categoriesViewModel)
                case .reviewConfirmed(let undo):
                    if let undo { AgentReviewConfirm.undo(undo) }
                case .transaction(let transaction):
                    guard let current = store.transactionById[transaction.id] else { return }
                    try await store.delete(current)
                case .series(let id):
                    guard store.recurringSeries.contains(where: { $0.id == id }) else { return }
                    try await store.deleteSeries(id: id, deleteTransactions: true)
                case .fact(let change):
                    await memory.revert(change)
                case .goal, .goalContribution, .debt, .debtRepayment, .asset, .assetValuation, .goalChanged, .debtChanged:
                    await Self.undoPlan(record, goals: goals, debts: debts, assets: assets)
                case .subscriptionState(let seriesId, let paused):
                    guard store.recurringSeries.contains(where: { $0.id == seriesId }) else { return }
                    if paused {
                        try await store.resumeSubscription(id: seriesId)
                    } else {
                        try await store.pauseSubscription(id: seriesId)
                    }
                case .transactionEdited(let before, let subcategoryIds):
                    guard store.transactionById[before.id] != nil else { return }
                    try await store.update(before)
                    if let undo = editedReviews.byId.removeValue(forKey: before.id) { AgentReviewConfirm.undo(undo) }
                    if !subcategoryIds.isEmpty {
                        categoriesViewModel.linkSubcategoriesToTransaction(transactionId: before.id, subcategoryIds: subcategoryIds)
                    }
                case .transactionDeleted(let transaction, let subcategoryIds):
                    guard store.transactionById[transaction.id] == nil else { return }
                    _ = try await store.add(transaction)
                    if !subcategoryIds.isEmpty {
                        categoriesViewModel.linkSubcategoriesToTransaction(transactionId: transaction.id, subcategoryIds: subcategoryIds)
                    }
                case .budget(let budget):
                    guard let category = store.categoryById[budget.categoryId] else { return }
                    if let previous = budget.previousAmount {
                        categoriesViewModel.setBudget(for: budget.categoryId, amount: previous, period: budget.previousPeriod, resetDay: category.budgetResetDay)
                    } else {
                        categoriesViewModel.removeBudget(for: budget.categoryId)
                    }
                }
            }
        )
    }
}

extension AgentDraftBook.Writer {
    /// Saves a goal, money towards it, a debt, a repayment, an asset or its valuation through
    /// GoalStore, DebtStore and AssetStore. What the draft tools checked is checked again here,
    /// since time passes before Save: a new debt or asset still fits the free plan or Pro, and a repayment
    /// still fits in what is left (two drafts for the same debt, or a repayment added by hand
    /// since).
    static func savePlan(
        _ operation: AgentDraftOperation,
        goals: GoalStore?,
        debts: DebtStore?,
        assets: AssetStore? = nil,
        isPro: () -> Bool = { true }
    ) async throws -> AgentSavedRecord {
        switch operation {
        case .goal(let goal):
            guard let goals else { throw AgentDraftError.planGone }
            await goals.add(goal)
            return .goal(goal.id)
        case .goalContribution(let goalId, let contribution):
            guard let goals, goals.goal(id: goalId) != nil else { throw AgentDraftError.planGone }
            await goals.addContribution(contribution, to: goalId)
            return .goalContribution(goalId: goalId, contributionId: contribution.id)
        case .debt(let debt):
            guard let debts else { throw AgentDraftError.planGone }
            guard FreeLimit.debts.allowsAnother(kept: debts.openCount, isPro: isPro()) else { throw AgentDraftError.needsPro }
            await debts.add(debt)
            return .debt(debt.id)
        case .debtRepayment(let debtId, let repayment):
            guard let debts, let debt = debts.debt(id: debtId) else { throw AgentDraftError.planGone }
            guard repayment.amount <= debt.remaining + PersonalDebt.centTolerance else {
                throw AgentDraftError.overRepayment
            }
            await debts.addRepayment(repayment, to: debtId)
            return .debtRepayment(debtId: debtId, repaymentId: repayment.id)
        case .asset(let asset):
            guard let assets else { throw AgentDraftError.planGone }
            guard FreeLimit.assets.allowsAnother(kept: assets.held.count, isPro: isPro()) else { throw AgentDraftError.needsPro }
            await assets.add(asset)
            return .asset(asset.id)
        case .assetValuation(let assetId, let valuation):
            guard let assets, assets.asset(id: assetId) != nil else { throw AgentDraftError.planGone }
            await assets.addValuation(valuation, to: assetId)
            return .assetValuation(assetId: assetId, valuationId: valuation.id)
        case .goalChange(let before, let after):
            // The card showed what was there: it must still be there.
            guard let goals, goals.goal(id: before.id) == before else { throw AgentDraftError.recordChanged }
            await goals.update(after)
            _ = await goals.refreshReached(goalId: after.id)
            return .goalChanged(before: before)
        case .debtChange(let before, let after):
            guard let debts, debts.debt(id: before.id) == before else { throw AgentDraftError.recordChanged }
            await debts.update(after)
            return .debtChanged(before: before)
        default:
            throw AgentDraftError.planGone
        }
    }

    /// Takes back what `savePlan` wrote: deletes the goal, the debt, the asset or the entry.
    static func undoPlan(_ record: AgentSavedRecord, goals: GoalStore?, debts: DebtStore?, assets: AssetStore? = nil) async {
        switch record {
        case .goal(let id):
            await goals?.delete(id: id)
        case .goalContribution(let goalId, let contributionId):
            await goals?.deleteContribution(id: contributionId, from: goalId)
        case .debt(let id):
            await debts?.delete(id: id)
        case .debtRepayment(let debtId, let repaymentId):
            await debts?.deleteRepayment(id: repaymentId, from: debtId)
        case .asset(let id):
            await assets?.delete(id: id)
        case .assetValuation(let assetId, let valuationId):
            await assets?.deleteValuation(id: valuationId, from: assetId)
        case .goalChanged(let before):
            await goals?.update(before)
            _ = await goals?.refreshReached(goalId: before.id)
        case .debtChanged(let before):
            await debts?.update(before)
        default:
            break
        }
    }
}
