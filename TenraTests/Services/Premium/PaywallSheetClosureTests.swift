//
//  PaywallSheetClosureTests.swift
//  TenraTests
//
//  In 1.12 every gate opened its Pro form when the paywall was closed without buying: an
//  unlabelled trailing closure binds to the last closure parameter, and that had become
//  `onDismiss`. Pins that it lands on `onUnlocked`, and that closing calls only `onDismiss`.
//

import SwiftUI
import Testing
@testable import Tenra

@MainActor
struct PaywallSheetClosureTests {

    /// The modifier `paywallSheet` put on the view.
    private func modifier(of view: some View) throws -> PaywallSheet {
        try #require(Mirror(reflecting: view).children.first { $0.label == "modifier" }?.value as? PaywallSheet)
    }

    @Test("A trailing closure is what happens once Pro is unlocked, not when the paywall closes")
    func trailingClosureIsUnlocked() throws {
        var opened = false
        let sheet = try modifier(of: Text("").paywallSheet(isPresented: .constant(false), source: .debtAdd) { opened = true })

        #expect(sheet.onDismiss == nil)
        sheet.onDismiss?()
        #expect(!opened)
        sheet.onUnlocked?()
        #expect(opened)
    }

    @Test("Named, each closure is its own")
    func namedClosures() throws {
        var log: [String] = []
        let sheet = try modifier(of: Text("").paywallSheet(
            isPresented: .constant(false),
            source: .onboarding,
            onDismiss: { log.append("dismiss") },
            onUnlocked: { log.append("unlocked") }
        ))
        sheet.onDismiss?()
        #expect(log == ["dismiss"])
        sheet.onUnlocked?()
        #expect(log == ["dismiss", "unlocked"])
    }
}
