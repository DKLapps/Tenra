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
    }

    @Test func offWithoutSetup() {
        // Tests never set the SDK up, so nothing is captured and no id goes to RevenueCat.
        #expect(ProductAnalytics.shared.isConfigured == false)
        #expect(ProductAnalytics.shared.distinctId == nil)
    }
}
