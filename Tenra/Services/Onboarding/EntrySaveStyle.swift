//
//  EntrySaveStyle.swift
//  Tenra
//
//  Which buttons save a new entry in the add form (TransactionAddModal): "Save" with the day in a
//  menu beside it, or "Yesterday / Today / Date", where a tap on the day saves. Newcomers read
//  the day buttons as a date picker and left with an amount typed; people with a history know
//  them. So it is decided once, on Home after the first full load, and kept for good: nobody's
//  buttons change under them (the owner's decision, 2026-12-30).
//

import Foundation

enum EntrySaveStyle {
    /// UserDefaults: true, a "Save" button; false, the day buttons; absent, not decided yet.
    nonisolated static let key = "addForm.savesWithButton"

    /// The buttons the form shows. The day buttons until it is decided: before the full load
    /// nobody knows whether there are records.
    nonisolated static func current(defaults: UserDefaults = .standard) -> DateButtonsStyle {
        defaults.bool(forKey: key) ? .save : .days
    }

    /// Decides once, with the records loaded: "Save" for someone who has none.
    nonisolated static func decide(recordCount: Int, defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: key) == nil else { return }
        defaults.set(recordCount == 0, forKey: key)
    }
}
