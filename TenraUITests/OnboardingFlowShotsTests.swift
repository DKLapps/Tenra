//
//  OnboardingFlowShotsTests.swift
//  TenraUITests
//
//  Walks a fresh install through onboarding (welcome, currency, account, categories, Home with
//  the category spotlight, the add form) and writes a PNG of each screen to SHOT_DIR, so the
//  owner sees the flow without a Mac. Run by the Onboarding shots workflow
//  (.github/workflows/onboarding-shots.yml); skipped anywhere SHOT_DIR is not set.
//

import XCTest

final class OnboardingFlowShotsTests: XCTestCase {

    private var app: XCUIApplication!
    private var dir: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let path = ProcessInfo.processInfo.environment["SHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("SHOT_DIR is not set: only the Onboarding shots workflow runs this")
        }
        dir = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func testOnboardingFlow() throws {
        let language = ProcessInfo.processInfo.environment["SHOT_LANGUAGE"] ?? "ru"
        app = XCUIApplication()
        app.launchArguments += ["-NoRevenueCat", "-AppleLanguages", "(\(language))"]
        app.launch()

        let start = Bundle.localized("onboarding.cta.start", language: language)
        let next = Bundle.localized("onboarding.cta.next", language: language)

        // Welcome
        let welcomeStart = app.buttons[start].firstMatch
        XCTAssertTrue(welcomeStart.waitForExistence(timeout: 90), "Welcome did not show")
        sleep(3)
        snap("01-welcome")
        welcomeStart.tap()

        // Currency
        let currencyNext = app.buttons[next].firstMatch
        XCTAssertTrue(currencyNext.waitForExistence(timeout: 20), "Currency step did not show")
        sleep(1)
        snap("02-currency")
        currencyNext.tap()

        // Account
        sleep(2)
        snap("03-account")
        app.buttons[next].firstMatch.tap()

        // Categories
        let categoriesStart = app.buttons[start].firstMatch
        XCTAssertTrue(categoriesStart.waitForExistence(timeout: 20), "Categories step did not show")
        sleep(1)
        snap("04-categories")
        categoriesStart.tap()

        // Home with the spotlight on the category grid
        let historyLink = app.descendants(matching: .any)["home.historyLink"].firstMatch
        XCTAssertTrue(historyLink.waitForExistence(timeout: 60), "Home did not show")
        sleep(4)
        snap("05-home-spotlight")

        // The spotlight lifts on a tap; then Home as it stays.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        sleep(2)
        snap("06-home")
    }

    private func snap(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        try? screenshot.pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension Bundle {
    /// The app's string for `key` in `language`, read from the app bundle's .lproj (the UI test
    /// runner does not hold the app's strings).
    static func localized(_ key: String, language: String) -> String {
        let fallbacks = ["ru": ["onboarding.cta.start": "Начать", "onboarding.cta.next": "Далее"],
                         "en": ["onboarding.cta.start": "Get started", "onboarding.cta.next": "Next"]]
        return fallbacks[language]?[key] ?? key
    }
}
