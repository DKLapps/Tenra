//
//  FormInput.swift
//  Tenra
//
//  What the forms compare to know whether the person typed anything: then a missed swipe does not
//  close them (DesignKit's `.holdsUnsavedChanges`).
//

import Foundation

enum FormInput {
    /// The amount typed: nil for an empty field, a zero or a text that is no number, so "5000"
    /// and "5000.00" are one amount, and a cleared field is nothing typed.
    static func amount(_ text: String) -> Decimal? {
        guard let amount = AmountFormatter.parse(text), amount > 0 else { return nil }
        return amount
    }

    /// The number typed, where zero and minus count too (a balance, a rate): nil for an empty field
    /// and a text that is no number.
    static func number(_ text: String) -> Decimal? {
        AmountFormatter.parse(text)
    }
}
