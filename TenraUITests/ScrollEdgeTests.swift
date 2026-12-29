import XCTest

/// Probe only (not for merge): the paged category screens in the demo app, with real drags.
final class ScrollEdgeTests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private var out: String { env["OUT"] ?? "/tmp" }
    private var tag: String { (env["SIMULATOR_DEVICE_NAME"] ?? "x").replacingOccurrences(of: " ", with: "") }
    private var app: XCUIApplication!
    private var log = ""

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(out)/\(tag)-\(name).png"))
    }
    private func note(_ s: String) {
        log += s + "\n"
        try? log.write(toFile: "\(out)/\(tag)-log.txt", atomically: true, encoding: .utf8)
    }
    private func drag(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: .init(dx: x1, dy: y1)).press(
            forDuration: 0.02, thenDragTo: w.coordinate(withNormalizedOffset: .init(dx: x2, dy: y2)),
            withVelocity: 900, thenHoldForDuration: 0.05)
        sleep(1)
    }
    private var bar: String { app.navigationBars.firstMatch.identifier }
    private var prev: XCUIElement { 
        let below = app.navigationBars.firstMatch.frame.maxY
        return app.buttons.matching(NSPredicate(format: "label == %@", "Назад")).allElementsBoundByIndex
            .first { $0.frame.minY > below && $0.isHittable } ?? app.buttons["none"]
    }
    /// The big texts on screen: the period's name and amount.
    private var heading: String {
        app.staticTexts.allElementsBoundByIndex.prefix(40).filter { $0.exists && $0.isHittable }.prefix(4).map(\.label).joined(separator: " | ")
    }

    private func launch(old: Bool) {
        app = XCUIApplication()
        app.launchArguments += ["-ScreenshotDemo", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_KZ"]
        app.launchEnvironment["SCREENSHOT_DEMO_CURRENCY"] = "KZT"
        if old { app.launchEnvironment["OLD_PAGER"] = "1" }
        app.launch()
        _ = app.descendants(matching: .any)["home.historyLink"].firstMatch.waitForExistence(timeout: 120)
        sleep(5)
    }

    private func walk(_ v: String) {
        let tabs = app.tabBars.firstMatch
        tabs.buttons.element(boundBy: 1).tap()
        _ = app.descendants(matching: .any)["insights.healthScore"].firstMatch.waitForExistence(timeout: 180)
        sleep(2)
        let card = app.descendants(matching: .any)["insights.card.top_spending"].firstMatch
        for _ in 0..<8 where !(card.exists && card.isHittable) { app.swipeUp() }
        card.tap(); sleep(2)
        note("\(v) opened \(bar)")
        if prev.exists { prev.tap(); sleep(2) }
        shot("\(v)-1-paged-top"); note("\(v) heading \(heading)")
        drag(0.5, 0.75, 0.5, 0.45); shot("\(v)-2-paged-mid")
        for _ in 0..<4 { app.swipeUp() }
        sleep(1); shot("\(v)-3-paged-bottom")
        for _ in 0..<4 { app.swipeDown() }
        sleep(1)
        drag(0.15, 0.65, 0.85, 0.65); note("\(v) drag right in the middle: \(bar) \(heading)"); shot("\(v)-4-paged-older")
        drag(0.85, 0.65, 0.15, 0.65); note("\(v) drag left: \(heading)")
        // The drill-down: the category with most subcategories, "Groceries" or the first row.
        app.swipeUp()
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.5)).tap(); sleep(3)
        shot("\(v)-5-deep-top"); note("\(v) deep \(bar) \(heading)")
        drag(0.5, 0.75, 0.5, 0.45); shot("\(v)-6-deep-mid")
        for _ in 0..<4 { app.swipeUp() }
        sleep(1); shot("\(v)-7-deep-bottom")
        for _ in 0..<4 { app.swipeDown() }
        sleep(1)
        if prev.exists { prev.tap(); sleep(2) }
        note("\(v) deep prev \(heading)"); shot("\(v)-8-deep-prev")
        for _ in 0..<14 where prev.exists && prev.isEnabled { prev.tap(); usleep(700_000) }
        sleep(1); shot("\(v)-9-deep-oldest"); note("\(v) oldest \(heading)")
        drag(0.0, 0.6, 0.9, 0.6); note("\(v) edge back \(bar)"); shot("\(v)-10-after-edge")
        drag(0.0, 0.6, 0.9, 0.6); note("\(v) edge back \(bar)")
    }

    func testOld() { launch(old: true); walk("old") }
    func testNew() { launch(old: false); walk("new") }

    func testGuide() {
        for old in [true, false] {
            let v = old ? "old" : "new"
            launch(old: old)
            app.descendants(matching: .any)["home.settingsButton"].firstMatch.tap(); sleep(3)
            for title in ["Настроить автоматизацию Wallet", "Настроить уведомления банка"] {
                let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
                for _ in 0..<14 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
                guard row.exists else { note("\(v) no \(title)"); continue }
                row.tap(); sleep(2)
                let n = title == "Настроить автоматизацию Wallet" ? "wallet" : "bank"
                for p in 0..<4 {
                    drag(0.85, 0.5, 0.15, 0.5)
                    if p == 1 || p == 3 {
                        shot("\(v)-guide-\(n)-\(p)top")
                        drag(0.5, 0.7, 0.5, 0.5); shot("\(v)-guide-\(n)-\(p)mid")
                        app.swipeUp(); sleep(1); shot("\(v)-guide-\(n)-\(p)end")
                    }
                }
                note("\(v) guide \(bar)")
                drag(0.0, 0.5, 0.9, 0.5); note("\(v) guide back \(bar)")
            }
        }
    }
}
