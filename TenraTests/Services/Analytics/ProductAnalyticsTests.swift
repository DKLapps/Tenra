//
//  ProductAnalyticsTests.swift
//  TenraTests
//
//  PostHog's side of the counts (ProductAnalytics): what an error event may carry and the
//  person's properties. The SDK itself is never set up in tests (isAutomatedRun).
//

import Testing
import Foundation
@testable import Tenra

@Suite("ProductAnalytics")
@MainActor
struct ProductAnalyticsTests {

    @Test func safeTokenKeepsCodeAndDropsText() {
        #expect(ProductAnalytics.safeToken("NSCocoaErrorDomain") == "NSCocoaErrorDomain")
        #expect(ProductAnalytics.safeToken("Tenra.VoiceInputError") == "Tenra.VoiceInputError")
        #expect(ProductAnalytics.safeToken("could not be opened (134110)") == "could_not_be_opened_134110")
        // Non-ASCII (a name, a category in Russian) never rides along.
        #expect(ProductAnalytics.safeToken("Кофе Starbucks") == "_Starbucks")
        #expect(ProductAnalytics.safeToken(String(repeating: "a", count: 200)).count == 80)
    }

    @Test func personPropertiesCarryNoMoney() {
        let event = UsageEvent(
            kind: "m", name: "entries", value: "5", cohort: "2026-W50", day: 2,
            plan: "trial", entries: "5-9", reminder: true, capture: false,
            onboarding: "finished", furthest0: "entry", build: "96", ios: "26", lang: "ru"
        )
        let properties = ProductAnalytics.personProperties(event)
        #expect(properties["plan"] as? String == "trial")
        #expect(properties["entries"] as? String == "5-9")
        #expect(Set(properties.keys) == ["plan", "entries", "reminder", "auto_capture", "onboarding", "app_language"])

        // How many are kept, in ranges; what is not known yet is left out.
        let kept = ProductAnalytics.personProperties(event, kept: [.accounts: 3, .debts: 12, .deposits: 0])
        #expect(kept["kept_accounts"] as? String == "3")
        #expect(kept["kept_debts"] as? String == "5+")
        #expect(kept["kept_deposits"] as? String == "0")
        #expect(kept["kept_loans"] == nil)
    }

    @Test func eventPropertiesSplitThePaywallAndAddPostHogOnlyDetails() {
        func event(_ name: String, _ value: String) -> UsageEvent {
            UsageEvent(
                kind: "c", name: name, value: value, cohort: "2026-W50", day: 0,
                plan: "free", entries: "1", reminder: false, capture: false,
                onboarding: "finished", furthest0: "entry", build: "99", ios: "26", lang: "ru"
            )
        }
        let entry = ProductAnalytics.eventProperties(event("entry", ""), extra: ["entry_type": "expense"])
        #expect(entry["entry_type"] as? String == "expense")
        #expect(entry["kind"] as? String == "counter")
        // An extra never overwrites what the event itself says.
        let kept = ProductAnalytics.eventProperties(event("entry", ""), extra: ["kind": "other"])
        #expect(kept["kind"] as? String == "counter")
        let paywall = ProductAnalytics.eventProperties(event("paywall", "shown:insights:none"))
        #expect(paywall["paywall_step"] as? String == "shown")
        #expect(paywall["paywall_source"] as? String == "insights")
        #expect(paywall["paywall_plan"] as? String == "none")
    }

    @Test func offWithoutSetup() {
        // Tests never set the SDK up, so nothing is captured and no id goes to RevenueCat.
        #expect(ProductAnalytics.shared.isConfigured == false)
        #expect(ProductAnalytics.shared.distinctId == nil)
    }
}
