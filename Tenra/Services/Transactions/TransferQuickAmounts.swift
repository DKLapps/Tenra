//
//  TransferQuickAmounts.swift
//  Tenra
//
//  The ready amounts under a transfer: 50 000, 100 000 and 150 000 ₸, and in another currency
//  round amounts of about the same worth (100, 200 and 300 $). Next to "All" there are two at
//  most, and none above the balance: the chips keep to one row, clear of the date buttons.
//

import Foundation

enum TransferQuickAmounts {
    /// - Parameters:
    ///   - balance: What "All" stands for; nil when the row has no "All".
    ///   - convert: KZT into `currency`; nil when there is no rate yet.
    static func amounts(
        in currency: String,
        upTo balance: Double? = nil,
        convert: (Double, String) -> Double? = { CurrencyConverter.convertSync(amount: $0, from: "KZT", to: $1) }
    ) -> [Double] {
        let step = roundStep(near: convert(50_000, currency) ?? 100)
        guard let balance else { return [step, step * 2, step * 3] }
        return [step, step * 2].filter { $0 < balance }
    }

    /// The nearest of 1, 2, 5, 10, 20, 50, … (by ratio).
    static func roundStep(near value: Double) -> Double {
        guard value.isFinite, value > 1 else { return 1 }
        let power = pow(10, floor(log10(value)))
        let candidates = [1, 2, 5, 10].map { $0 * power }
        return candidates.min { abs(log($0 / value)) < abs(log($1 / value)) } ?? power
    }
}
