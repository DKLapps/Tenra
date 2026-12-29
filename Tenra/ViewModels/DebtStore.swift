//
//  DebtStore.swift
//  Tenra
//
//  Personal debts (docs/domains/goals-and-debts.md): the list the Finances card, the debt
//  screens and Ten read, and every change to it. A repayment that covers what is left settles
//  the debt; deleting that repayment opens it again. Settling by hand (the rest forgiven) and
//  reopening are the person's own choices.
//
//  Kept in CoreData v15 (v16: the person's order) through DebtRepository; nil keeps the debts in memory only (previews,
//  tests). The list reloads when the store is replaced (delete all data, a restored backup).
//  Debts are Tenra Pro: the screens gate adding one, the store does not.
//

import Foundation
import Observation

@Observable
final class DebtStore {
    /// Oldest first.
    private(set) var debts: [PersonalDebt] = []
    /// The kept debts have been read: an empty list means there are none.
    private(set) var isLoaded: Bool
    /// The repository's writes in the order they were asked for (SerialTaskQueue).
    @ObservationIgnored private let writes = SerialTaskQueue()

    /// Called after the debts change (and once they are read): net worth is recomputed. Set by
    /// AppCoordinator.
    @ObservationIgnored var didChange: () -> Void = {}

    @ObservationIgnored private let repository: DebtRepository?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var resetObserver: NSObjectProtocol?

    init(repository: DebtRepository?) {
        self.repository = repository
        self.isLoaded = repository == nil
        if let stack = repository?.stack {
            resetObserver = NotificationCenter.default.addObserver(
                forName: CoreDataStack.storeDidResetNotification,
                object: stack,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.loading = nil
                    Task { await self.load() }
                }
            }
        }
    }

    /// Reads the kept debts, once; later calls wait for that read.
    func load() async {
        if let loading { return await loading.value }
        guard let repository else { return }
        let task = Task { @MainActor in
            self.debts = await repository.all()
            self.isLoaded = true
            self.didChange()
        }
        loading = task
        await task.value
    }

    func debt(id: String) -> PersonalDebt? {
        debts.first { $0.id == id }
    }

    /// Open debts one way, in the order the person dragged them to (DesignKit 8.0.0's list);
    /// those never moved after, the soonest due first, those without a date after, oldest first.
    func open(_ direction: DebtDirection) -> [PersonalDebt] {
        Self.personFirst(debts.filter { $0.direction == direction && !$0.isSettled }) { lhs, rhs in
            switch (lhs.dueDate, rhs.dueDate) {
            case let (l?, r?) where l != r: return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.date < rhs.date
            }
        }
    }

    /// The debts not settled yet, both ways: what the free plan counts (`FreeLimit.debts`).
    var openCount: Int { debts.count { !$0.isSettled } }

    /// Settled debts, in the person's order; those never moved after, the latest first.
    var settled: [PersonalDebt] {
        Self.personFirst(debts.filter(\.isSettled)) {
            ($0.settledAt ?? .distantPast) > ($1.settledAt ?? .distantPast)
        }
    }

    /// The debts the person placed (`order`) first, by their place; the rest by `rule`.
    private static func personFirst(
        _ debts: [PersonalDebt],
        by rule: (PersonalDebt, PersonalDebt) -> Bool
    ) -> [PersonalDebt] {
        debts.sorted { lhs, rhs in
            switch (lhs.order, rhs.order) {
            case let (l?, r?) where l != r: return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return rule(lhs, rhs)
            }
        }
    }

    /// What is still owed one way, in `currency`.
    func total(_ direction: DebtDirection, in currency: String) -> Double {
        open(direction).reduce(0) { sum, debt in
            sum + (CurrencyConverter.convertSync(amount: debt.remaining, from: debt.currency, to: currency) ?? debt.remaining)
        }
    }

    /// What is left of the open debts one way, in their own currencies (net worth).
    func netWorthHoldings(_ direction: DebtDirection) -> [NetWorthCalculator.Holding] {
        open(direction).map { NetWorthCalculator.Holding(amount: $0.remaining, currency: $0.currency) }
    }

    // MARK: - Changes

    func add(_ debt: PersonalDebt) async {
        // A change made before the first read finishes would be overwritten by it.
        await load()
        debts.append(debt)
        await writes.run { [repository] in await repository?.save(debt) }
        didChange()
    }

    /// Writes the debt over its earlier copy.
    func update(_ debt: PersonalDebt) async {
        await load()
        guard let index = debts.firstIndex(where: { $0.id == debt.id }) else { return }
        debts[index] = debt
        await writes.run { [repository] in await repository?.save(debt) }
        didChange()
    }

    func delete(id: String) async {
        await load()
        debts.removeAll { $0.id == id }
        await writes.run { [repository] in await repository?.delete(id: id) }
        didChange()
    }

    /// The debts of one list in the order the person dragged them to: each gets its place, in
    /// memory at once (the list moves while the finger does), then kept.
    func reorder(_ orderedIds: [String]) async {
        await load()
        await save(placing(orderedIds))
    }

    /// A step of a drag in DesignKit's `CardList`: the debts take their places at once (the
    /// card moves under the finger and the next step reads the new order), saved after.
    func move(_ orderedIds: [String]) {
        let moved = placing(orderedIds)
        Task { await save(moved) }
    }

    /// The listed debts take the places 0, 1, …; returns the ids that moved.
    private func placing(_ orderedIds: [String]) -> [String] {
        var moved: [String] = []
        for (index, id) in orderedIds.enumerated() {
            guard let i = debts.firstIndex(where: { $0.id == id }), debts[i].order != index else { continue }
            debts[i].order = index
            moved.append(id)
        }
        return moved
    }

    /// Saves the debts as they are now (a later step's places, not an earlier one's).
    private func save(_ ids: [String]) async {
        for id in ids {
            if let debt = debts.first(where: { $0.id == id }) {
                await writes.run { [repository] in await repository?.save(debt) }
            }
        }
    }

    /// Adds a repayment; one that covers what is left settles the debt on its date.
    func addRepayment(_ repayment: DebtRepayment, to debtId: String) async {
        await load()
        guard var debt = debt(id: debtId) else { return }
        debt.repayments.append(repayment)
        debt.repayments.sort { $0.date < $1.date }
        if debt.settledAt == nil, debt.isCovered {
            debt.settledAt = repayment.date
        }
        await update(debt)
    }

    /// Deletes a repayment; a debt its repayments settled is open again once they no longer
    /// cover it, whichever one goes. One settled by hand (the rest forgiven) never was covered,
    /// and stays settled.
    func deleteRepayment(id: String, from debtId: String) async {
        await load()
        guard var debt = debt(id: debtId), debt.repayments.contains(where: { $0.id == id }) else { return }
        let wasCovered = debt.isCovered
        debt.repayments.removeAll { $0.id == id }
        if debt.settledAt != nil, wasCovered, !debt.isCovered {
            debt.settledAt = nil
        }
        await update(debt)
    }

    /// Settles the debt by hand (returned outside the app, or the rest forgiven).
    func settle(id: String, at date: Date = Date()) async {
        await load()
        guard var debt = debt(id: id), debt.settledAt == nil else { return }
        debt.settledAt = date
        await update(debt)
    }

    func reopen(id: String) async {
        await load()
        guard var debt = debt(id: id), debt.settledAt != nil else { return }
        debt.settledAt = nil
        await update(debt)
    }
}
