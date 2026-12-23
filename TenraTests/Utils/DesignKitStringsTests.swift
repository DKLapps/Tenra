//
//  DesignKitStringsTests.swift
//  TenraTests
//
//  DesignKit's components read their strings from the app's tables. A key with arguments takes
//  them from the interpolation of its English default, and the translation places them.
//

import Testing
import Foundation
@testable import Tenra

struct DesignKitStringsTests {

    /// The app bundle's localization for `language`: the test host is the app.
    private func bundle(_ language: String) throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        return try #require(Bundle(path: path))
    }

    /// As `StepTracker` asks for it (VoiceOver in the CSV import).
    private func step(_ position: Int, of count: Int, in language: String) throws -> String {
        String(localized: "steps.position", defaultValue: "Step \(position) of \(count)", bundle: try bundle(language))
    }

    @Test("A translated step takes its numbers, in the language's order")
    func stepPosition() throws {
        #expect(try step(2, of: 4, in: "ru") == "Шаг 2 из 4")
        #expect(try step(2, of: 4, in: "ko") == "4단계 중 2단계")
    }
}
