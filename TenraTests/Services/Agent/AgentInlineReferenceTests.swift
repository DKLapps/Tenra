//
//  AgentInlineReferenceTests.swift
//  TenraTests
//
//  The `ten:` links inside Ten's reply text (AgentInlineReference, docs/plans/
//  2026-12-11-ten-reply-ui.md §4.2): each kind parses with its parts, a merchant keeps its
//  spaces, a change knows when a rise is bad, a figure comes from a tool result with its
//  currency, and anything else (another scheme, a missing part, a day that is not one, an
//  unknown screen) is not a reference, so its words stay plain text.
//

import Foundation
import Testing
@testable import Tenra

struct AgentInlineReferenceTests {

    private func reference(_ link: String) -> AgentInlineReference? {
        URL(string: link).flatMap(AgentInlineReference.init(url:))
    }

    @Test func eachKindParses() {
        #expect(reference("ten:cat/cat_cafe") == .category("cat_cafe"))
        #expect(reference("ten:sub/sub_taxi") == .subcategory("sub_taxi"))
        #expect(reference("ten:acc/acc_kaspi") == .account("acc_kaspi"))
        #expect(reference("ten:merchant/Magnum%20Cash%20%26%20Carry") == .merchant("Magnum Cash & Carry"))
        #expect(reference("ten:date/2026-12-25") == .date("2026-12-25"))
        #expect(reference("ten:amt/r2/accounts.0.balance") == .amount(source: "r2", path: "accounts.0.balance"))
        #expect(reference("ten:open/budgets") == .open(.budgets, targetId: nil))
        #expect(reference("ten:open/category/cat_cafe") == .open(.category, targetId: "cat_cafe"))
    }

    @Test func aChangeKnowsWhenARiseIsBad() {
        #expect(reference("ten:delta/r3/change_percent") == .change(source: "r3", path: "change_percent", riseIsGood: true))
        #expect(reference("ten:delta/r3/change_percent?good=down") == .change(source: "r3", path: "change_percent", riseIsGood: false))
    }

    @Test func anythingElseIsNotAReference() {
        #expect(reference("https://tenra.app/cat/cat_cafe") == nil)
        #expect(reference("ten:cat") == nil)
        #expect(reference("ten:date/25-12-2026") == nil)
        #expect(reference("ten:amt/r2") == nil)
        #expect(reference("ten:open/nowhere") == nil)
        #expect(reference("ten:weather/today") == nil)
    }

    @Test func aFigureComesFromItsResult() {
        let results: [String: JSONValue] = [
            "r1": ["currency": "KZT", "total": 243_700, "change_percent": -12, "count": 14,
                   "accounts": [["currency": "USD", "balance": 500]]],
        ]
        #expect(AgentInlineReference.figure(source: "r1", path: "total", results: results) == .amount(243_700, currency: "KZT"))
        #expect(AgentInlineReference.figure(source: "r1", path: "accounts.0.balance", results: results) == .amount(500, currency: "USD"))
        #expect(AgentInlineReference.figure(source: "r1", path: "change_percent", results: results) == .percent(-12))
        #expect(AgentInlineReference.figure(source: "r1", path: "count", results: results) == .count(14))
        #expect(AgentInlineReference.figure(source: "r9", path: "total", results: results) == nil)
        #expect(AgentInlineReference.figure(source: "r1", path: "accounts", results: results) == nil)
    }
}
