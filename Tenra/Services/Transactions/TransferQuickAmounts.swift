//
//  TransferQuickAmounts.swift
//  Tenra
//
//  The ready amounts under a transfer: 50 000, 100 000 and 150 000 ₸, and in another currency
//  round amounts of about the same worth (100, 200 and 300 $).
//

import Foundation

enum TransferQuickAmounts {
    /// - Parameter convert: KZT into `currency`; nil when there is no rate yet.
    static func amounts(
        in currency: String,
        convert: (Double, String) -> Double? = { CurrencyConverter.convertSync(amount: $0, from: "KZT", to: $1) }
    ) -> [Double] {
        let step = roundStep(near: convert(50_000, currency) ?? 100)
        return [step, step * 2, step * 3]
    }

    /// The nearest of 1, 2, 5, 10, 20, 50, … (by ratio).
    static func roundStep(near value: Double) -> Double {
        guard value.isFinite, value > 1 else { return 1 }
        let power = pow(10, floor(log10(value)))
        let candidates = [1, 2, 5, 10].map { $0 * power }
        return candidates.min { abs(log($0 / value)) < abs(log($1 / value)) } ?? power
    }
}
