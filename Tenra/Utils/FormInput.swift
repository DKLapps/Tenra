//
//  FormInput.swift
//  Tenra
//
//  What the forms compare to know whether the person typed anything ("Close without saving?",
//  DesignKit's `.confirmsUnsavedChanges`).
//

import Foundation

enum FormInput {
    /// The amount typed: nil for an empty field, a zero or a text that is no number, so "5000"
    /// and "5000.00" are one amount, and a cleared field is nothing typed.
    static func amount(_ text: String) -> Decimal? {
        guard let amount = AmountFormatter.parse(text), amount > 0 else { return nil }
        return amount
    }
}
