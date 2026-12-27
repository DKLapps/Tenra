import StoreKitTest
import XCTest

/// Temporary, not for main: a fresh install buys the annual trial on the live paywall from a
/// StoreKit test store. Statistics are off, so nothing reaches the charts of use.
final class TmpPurchaseCheckTests: XCTestCase {
    @MainActor
    func testTrial() throws {
        continueAfterFailure = false
        let store = try SKTestSession(configurationFileNamed: "PurchaseCheck")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true

        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-usage.enabled", "<false/>"]
        app.launch()
        tap(app.buttons["Get started"], 90)
        tap(app.buttons["Next"], 30); sleep(2)
        tap(app.buttons["Next"], 30); sleep(1)
        tap(app.buttons["Get started"], 30); sleep(5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap(); sleep(2)
        snap("1-home")
        tap(app.buttons["home.settingsButton"], 20); sleep(2)
        tap(app.buttons["settings.pro.subscribe"], 20)
        sleep(12)
        snap("2-paywall")
        print("PAYWALL BUTTONS: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        print("PAYWALL TEXTS: \(app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label))")
        let words = ["free", "trial", "continue", "subscribe"]
        let candidates = app.buttons.allElementsBoundByIndex.filter { button in
            button.isHittable && words.contains { button.label.lowercased().contains($0) }
        }
        let buy = try XCTUnwrap(candidates.max { $0.frame.minY < $1.frame.minY }, "no buy button")
        print("BUY: \(buy.label)")
        buy.tap()
        for second in 1...30 {
            sleep(1)
            if second == 3 || second == 15 { snap("3-after-\(second)s") }
            if !app.buttons["settings.pro.subscribe"].exists, second > 5, app.alerts.count == 0 { break }
        }
        print("TRANSACTIONS: \(store.allTransactions().map { "\($0.productIdentifier) \($0.state.rawValue)" })")
        print("ALERTS: \(app.alerts.allElementsBoundByIndex.map { $0.staticTexts.allElementsBoundByIndex.map(\.label) })")
        print("AFTER BUTTONS: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        print("AFTER TEXTS: \(app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label))")
        snap("4-end")
        XCTAssertEqual(store.allTransactions().map(\.productIdentifier), ["tenra.pro.annual"])
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(app.buttons["settings.pro.subscribe"].exists, "Pro is not on after the purchase")
    }

    @MainActor
    private func tap(_ element: XCUIElement, _ timeout: TimeInterval) {
        XCTAssertTrue(element.firstMatch.waitForExistence(timeout: timeout), "\(element) is not there")
        element.firstMatch.tap()
    }

    @MainActor
    private func snap(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }
}
