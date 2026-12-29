//
//  PaywallProbeTests.swift
//  Throwaway: how the onboarding paywall of 1.12 looks after the first-expense step.
//
import StoreKitTest
import XCTest

final class PaywallProbeTests: XCTestCase {
    private var app: XCUIApplication!
    private var dir: URL!
    private var report = ""
    private var session: SKTestSession?

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let path = ProcessInfo.processInfo.environment["SHOT_DIR"], !path.isEmpty else { throw XCTSkip("no SHOT_DIR") }
        dir = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let file = ProcessInfo.processInfo.environment["STOREKIT_FILE"] {
            do {
                let s = try SKTestSession(contentsOf: URL(fileURLWithPath: file))
                s.resetToDefaultState(); s.clearTransactions(); s.storefront = "KAZ"
                session = s
            } catch { report += "SKTestSession failed: \(error)\n" }
        }
    }

    func test0Warm() { app = XCUIApplication(); app.launchArguments = ["-NoRevenueCat", "-PaywallProbe"]; app.launch(); sleep(25); snap("warm"); app.terminate() }
    func test1Close() { walk("close", buy: false) }
    func test2Buy() { walk("buy", buy: true) }

    private func walk(_ tag: String, buy: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-NoRevenueCat", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_KZ", "-hasCompletedOnboarding", "NO", "-PaywallProbe"]
        app.launch()
        let start = "Начать", next = "Далее"
        guard app.buttons[start].firstMatch.waitForExistence(timeout: 90) else { return finish(tag, "no welcome") }
        sleep(45) // the launch check asks for the offerings; StoreKit is slow on a cold simulator
        app.buttons[start].firstMatch.tap()
        guard app.buttons[next].firstMatch.waitForExistence(timeout: 60) else { return finish(tag, "no currency") }
        sleep(2); app.buttons[next].firstMatch.tap()
        sleep(3); app.buttons[next].firstMatch.tap()
        sleep(3)
        snap("\(tag)-1-categories")
        app.buttons[start].firstMatch.tap()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let cta = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Попробовать'")).firstMatch
        let came = cta.waitForExistence(timeout: 40)
        report += "[\(tag)] paywall=\(came) hittable=\(came && cta.isHittable) system alert=\(board.alerts.firstMatch.exists)\n"
        sleep(3); snap("\(tag)-2-paywall")
        guard came else { return finish(tag, "no paywall") }
        if buy {
            cta.tap(); sleep(12); snap("\(tag)-3-after-buy")
        } else {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 408, dy: 94)).tap()
            for i in 0..<6 { usleep(400_000); snap("\(tag)-3-closing-\(i)"); report += "[\(tag)] closing \(i): paywall=\(cta.exists)\n" }
            sleep(4)
            report += "[\(tag)] home=\(app.buttons["home.settingsButton"].exists) paywall=\(cta.exists)\n"
        }
        finish(tag, "done")
    }

    private func note(_ tag: String, _ step: String) {
        let k = app.keyboards.firstMatch
        report += "[\(tag)] \(step): keyboard=\(k.exists ? "\(k.frame)" : "none") window=\(app.windows.firstMatch.frame)\n"
    }

    private func finish(_ tag: String, _ outcome: String) {
        snap("\(tag)-9-end")
        report += "[\(tag)] \(outcome)\n"
        if outcome != "done" { report += app.debugDescription.prefix(6000) + "\n" }
        try? report.write(to: dir.appendingPathComponent("report-\(tag).txt"), atomically: true, encoding: .utf8)
        app.terminate()
    }

    private func snap(_ name: String) {
        let image = XCUIScreen.main.screenshot().image
        try? image.jpegData(compressionQuality: 0.6)?.write(to: dir.appendingPathComponent("\(name).jpg"))
    }
}
