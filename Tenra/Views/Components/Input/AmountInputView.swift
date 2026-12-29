//
//  AmountInputView.swift
//  Tenra
//
//  Adapter over DesignKit's CurrencyAmountInput (1.10.0): Tenra's AppSettings give the
//  currencies to offer and the quick-access sheet.
//

import SwiftUI

struct AmountInputView: View {
    @Binding var amount: String
    @Binding var selectedCurrency: String
    let errorMessage: String?
    let baseCurrency: String
    let accountCurrencies: Set<String>
    let appSettings: AppSettings
    /// Currency of the "≈" line (DesignKit 1.14.0): the account the amount goes to, as the
    /// saved row shows it (TransactionConversion). nil shows the base currency.
    var equivalentCurrency: String? = nil
    /// When set, the amount is entered via the in-app calculator keypad instead of the
    /// system keyboard: the large display reads from this model (the host owns it and
    /// mirrors `model.amountText` into `amount`). The keypad itself is placed by the host.
    var calculatorModel: CalculatorInputModel? = nil
    /// Called when the calculator display is tapped (host re-activates the keypad and
    /// dismisses the system keyboard from a sibling text field).
    var onCalculatorTap: (() -> Void)? = nil
    var onAmountChange: ((String) -> Void)? = nil
    /// `.trailing`: the amount in the middle and the chip after it (DesignKit 9.28.0), in a transfer,
    /// a top-up, a new entry and an entry being edited; under it in the other forms.
    var currencyPlacement: CurrencyAmountInput.CurrencyPlacement = .below

    @State private var showingCustomize = false

    var body: some View {
        // DesignKit's CurrencyAmountInput (1.10.0); FX through DesignKitCurrencyConverter
        // (wired in DesignKitBridge), the currencies and the customize sheet from AppSettings.
        CurrencyAmountInput(
            amount: $amount,
            currency: $selectedCurrency,
            baseCurrency: baseCurrency,
            equivalentCurrency: equivalentCurrency,
            currencies: Array(accountCurrencies.union(appSettings.quickAccessCurrencies)),
            errorMessage: errorMessage,
            calculatorModel: calculatorModel,
            onCalculatorTap: onCalculatorTap,
            onAmountChange: onAmountChange,
            onCustomizeCurrencies: { showingCustomize = true },
            currencyPlacement: currencyPlacement
        )
        .quickAccessCurrencySheet(isPresented: $showingCustomize, appSettings: appSettings,
                                  accountCurrencies: accountCurrencies)
        // The amount is a button that focuses its hidden field: a tap on it keeps the keyboard.
        .keepsKeyboardOnTap()
    }
}

#Preview("Amount Input - Empty") {
    @Previewable @State var amount = ""
    @Previewable @State var currency = "KZT"

    return AmountInputView(
        amount: $amount,
        selectedCurrency: $currency,
        errorMessage: nil,
        baseCurrency: "KZT",
        accountCurrencies: ["KZT"],
        appSettings: .makeDefault()
    )
}

#Preview("Amount Input - With Value") {
    @Previewable @State var amount = "1234.56"
    @Previewable @State var currency = "USD"

    return AmountInputView(
        amount: $amount,
        selectedCurrency: $currency,
        errorMessage: nil,
        baseCurrency: "KZT",
        accountCurrencies: ["KZT"],
        appSettings: .makeDefault()
    )
}

#Preview("Amount Input - Error") {
    @Previewable @State var amount = "abc"
    @Previewable @State var currency = "EUR"

    return AmountInputView(
        amount: $amount,
        selectedCurrency: $currency,
        errorMessage: "Введите корректную сумму",
        baseCurrency: "KZT",
        accountCurrencies: ["KZT"],
        appSettings: .makeDefault()
    )
}
