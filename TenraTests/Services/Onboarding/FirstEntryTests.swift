//
//  FirstEntryTests.swift
//  TenraTests
//
//  What a person without records sees and people with a history don't: Ten's first-entry card on
//  Home (FirstEntryCard) and "Save" in the add form (EntrySaveStyle), decided once and kept.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
struct FirstEntryTests {

    private let defaults = UserDefaults(suiteName: "FirstEntryTests.\(UUID().uuidString)")!

    private func category(_ name: String, order: Int?, type: TransactionType = .expense) -> CustomCategory {
        CustomCategory(id: name, name: name, iconSource: .sfSymbol("cart"), colorHex: "#34C759", type: type, order: order)
    }

    // MARK: Save

    @Test("Before it is decided the form keeps the day buttons")
    func undecided() {
        #expect(EntrySaveStyle.current(defaults: defaults) == .days)
    }

    @Test("Without records: Save, and it stays after the first record")
    func newcomer() {
        EntrySaveStyle.decide(recordCount: 0, defaults: defaults)
        #expect(EntrySaveStyle.current(defaults: defaults) == .save)
        EntrySaveStyle.decide(recordCount: 12, defaults: defaults)
        #expect(EntrySaveStyle.current(defaults: defaults) == .save)
    }

    @Test("With records: the day buttons, and they stay when every record is deleted")
    func someoneWithAHistory() {
        EntrySaveStyle.decide(recordCount: 240, defaults: defaults)
        #expect(EntrySaveStyle.current(defaults: defaults) == .days)
        EntrySaveStyle.decide(recordCount: 0, defaults: defaults)
        #expect(EntrySaveStyle.current(defaults: defaults) == .days)
    }

    // MARK: The card

    @Test("The first three expense categories, in the grid's order")
    func choices() {
        let categories = [
            category("Transport", order: 2), category("Salary", order: 0, type: .income),
            category("Fun", order: 3), category("Groceries", order: 0), category("Cafe", order: 1),
        ]
        #expect(FirstEntryCard.choices(from: categories, recordCount: 0, hidden: false).map(\.name) == ["Groceries", "Cafe", "Transport"])
    }

    @Test("No card with a record, once hidden, or without categories")
    func noCard() {
        let categories = [category("Groceries", order: 0)]
        #expect(FirstEntryCard.choices(from: categories, recordCount: 1, hidden: false).isEmpty)
        #expect(FirstEntryCard.choices(from: categories, recordCount: 0, hidden: true).isEmpty)
        #expect(FirstEntryCard.choices(from: [], recordCount: 0, hidden: false).isEmpty)
    }
}
