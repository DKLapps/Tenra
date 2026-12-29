//
//  FormInputTests.swift
//  TenraTests
//
//  What the forms take for a typed amount before they ask "Close without saving?".
//

import Testing
import Foundation
@testable import Tenra

struct FormInputTests {

    @Test("Nothing, a zero and a text are no amount", arguments: ["", " ", "0", "0.00", "abc"])
    @MainActor func none(text: String) {
        #expect(FormInput.amount(text) == nil)
    }

    @Test("A number keeps its zero, and is one however it is written")
    @MainActor func number() {
        #expect(FormInput.number("") == nil)
        #expect(FormInput.number("0") == 0)
        #expect(FormInput.number("5000.0") == FormInput.number("5000"))
        #expect(FormInput.number("5000") != FormInput.number("500"))
    }

    @Test("One amount however it is written")
    @MainActor func sameAmount() {
        #expect(FormInput.amount("5000") == 5000)
        #expect(FormInput.amount("5 000,00") == 5000)
        #expect(FormInput.amount("5000.00") == FormInput.amount("5000"))
    }
}
